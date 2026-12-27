import CrewKit
import Foundation

/// Markdown as blocks a view can stack. Foundation does the reading (cmark-gfm, the same rules as the web page's).
struct Markdown: Equatable {
    indirect enum Block: Equatable {
        case text(AttributedString)
        case heading(Int, AttributedString)
        case code(name: String, String)
        case list([Item])
        case quote([Block])
        case table(Table)
        case rule
        case picture(FilePath, label: String)
    }

    struct Item: Equatable {
        enum Mark: Equatable { case bullet, number(Int), task(isDone: Bool) }
        var mark: Mark
        var blocks: [Block]
    }

    struct Table: Equatable {
        enum Side { case left, center, right }
        let sides: [Side]
        /// The first one is the header. Every row has one cell per column.
        let rows: [[AttributedString]]
    }

    let blocks: [Block]

    /// `isOwn`: what a person typed keeps its line breaks and everything that looks like HTML.
    init(_ text: String, isOwn: Bool = false) {
        guard let source = try? AttributedString(markdown: Self.prepared(text), options: .init(interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)) else {
            blocks = [.text(AttributedString(text))]
            return
        }
        let pieces = source.runs.map { run in
            Piece(path: run.presentationIntent?.components.reversed() ?? [], text: Self.plainer(source[run.range], run, isOwn: isOwn), picture: run.imageURL)
        }
        blocks = Self.blocks(pieces[...], 0)
    }

    // MARK: Before reading

    /// A line with nothing but "#", "-" or "1." would vanish as an empty heading or list item. People mean the sign.
    static func prepared(_ text: String) -> String {
        guard text.contains(where: { "#-*+.)".contains($0) }) else { return text }
        var fence: Substring?
        return text.components(separatedBy: "\n").map { line in
            let bare = line.drop { $0 == " " || $0 == ">" }
            if let mark = fence {
                if bare.hasPrefix(mark), bare.trimmingCharacters(in: .whitespaces).allSatisfy({ $0 == mark.first }) { fence = nil }
                return line
            }
            if let open = bare.prefixMatch(of: /`{3,}(?=[^`]*$)|~{3,}/) {
                fence = open.output
                return line
            }
            guard let match = bare.wholeMatch(of: /(\d{0,9})([#]{1,6}|[-*+.)])\s*/) else { return line }
            let (number, sign) = match.output.1.isEmpty ? ("", match.output.2) : (String(match.output.1), match.output.2)
            guard number.isEmpty != (sign == "." || sign == ")") else { return line }
            return line.dropLast(bare.count) + number + "\\" + sign
        }.joined(separator: "\n")
    }

    // MARK: Inside a line

    private struct Piece {
        let path: [PresentationIntent.IntentType]
        let text: AttributedString
        let picture: URL?
    }

    private static func plainer(_ part: AttributedSubstring, _ run: AttributedString.Runs.Run, isOwn: Bool) -> AttributedString {
        let kind = run.inlinePresentationIntent ?? []
        let characters = String(part.characters)
        var text = AttributedString(part)
        text.presentationIntent = nil
        if kind.contains(.softBreak) { text = AttributedString(isOwn ? "\n" : " ") }
        if kind.contains(.lineBreak) { text = AttributedString("\n") }
        if !isOwn, kind.contains(.inlineHTML) || kind.contains(.blockHTML) { text = AttributedString(withoutTags(characters)) }
        if let link = run.link { text.link = fileLink(link) } else if kind.contains(.code), let file = FilePath(characters) { text.link = file.url }
        return text
    }

    /// Tags of web pages say nothing here. Anything else in angle brackets, such as `Array<String>`, is text.
    static func withoutTags(_ text: String) -> String {
        text.replacing(/<br\s*\/?>/.ignoresCase()) { _ in "\n" }
            .replacing(/<\/?(?:a|abbr|b|big|blockquote|center|code|dd|del|details|div|dl|dt|em|figure|figcaption|font|h[1-6]|hr|i|img|ins|kbd|li|mark|ol|p|picture|pre|s|samp|small|source|span|strong|sub|summary|sup|table|tbody|td|tfoot|th|thead|tr|u|ul|var)(?:\s[^<>]*)?\/?>/.ignoresCase()) { _ in "" }
    }

    /// A link without a scheme leads to a file on the Mac. A place inside this text leads nowhere.
    private static func fileLink(_ link: URL) -> URL? {
        if let scheme = link.scheme, scheme != "file" { return link }
        let path = link.path(percentEncoded: false)
        guard !path.isEmpty, link.host() == nil else { return nil }
        let line = link.fragment().flatMap { $0.wholeMatch(of: /L(\d{1,7}).*/) }.map { ":" + $0.output.1 } ?? ""
        return (FilePath(path + line) ?? FilePath(path: path)).url
    }

    // MARK: Blocks

    private static func blocks(_ pieces: ArraySlice<Piece>, _ depth: Int) -> [Block] {
        groups(pieces, depth).flatMap { group -> [Block] in
            guard let first = group.first, depth < first.path.count else { return paragraph(group) }
            let whole = group.reduce(into: AttributedString()) { $0 += $1.text }
            switch first.path[depth].kind {
            case .header(let level): return [.heading(level, whole)]
            case .codeBlock(let name):
                let code = String(whole.characters)
                return [.code(name: name ?? "", code.hasSuffix("\n") ? String(code.dropLast()) : code)]
            case .thematicBreak: return [.rule]
            case .blockQuote: return [.quote(blocks(group, depth + 1))]
            case .orderedList: return [.list(items(group, depth + 1, isNumbered: true))]
            case .unorderedList: return [.list(items(group, depth + 1, isNumbered: false))]
            case .table(let columns): return [.table(table(group, depth + 1, columns))]
            default: return paragraph(group)
            }
        }
    }

    /// Neighbours that belong to the same block at this depth.
    private static func groups(_ pieces: ArraySlice<Piece>, _ depth: Int) -> [ArraySlice<Piece>] {
        func identity(_ piece: Piece) -> Int? { depth < piece.path.count ? piece.path[depth].identity : nil }
        var groups: [ArraySlice<Piece>] = [], start = pieces.startIndex
        for index in pieces.indices.dropFirst() where identity(pieces[index]) != identity(pieces[index - 1]) {
            groups.append(pieces[start..<index])
            start = index
        }
        if start < pieces.endIndex { groups.append(pieces[start...]) }
        return groups
    }

    /// Pictures stand between the lines around them.
    private static func paragraph(_ pieces: ArraySlice<Piece>) -> [Block] {
        var found: [Block] = [], text = AttributedString()
        func flush() {
            let bare = text.trimmed
            if !bare.characters.isEmpty { found.append(.text(bare)) }
            text = AttributedString()
        }
        for piece in pieces {
            if let picture = piece.picture, picture.scheme == nil, picture.host() == nil {
                flush()
                found.append(.picture(FilePath(path: picture.path(percentEncoded: false)), label: String(piece.text.characters)))
            } else if let picture = piece.picture {
                // A picture from the web is a link: loading it would tell a stranger's server that it was read.
                var label = piece.text.characters.isEmpty ? AttributedString(picture.host() ?? "") : piece.text
                label.link = picture
                text += label
            } else { text += piece.text }
        }
        flush()
        return found
    }

    private static func items(_ pieces: ArraySlice<Piece>, _ depth: Int, isNumbered: Bool) -> [Item] {
        groups(pieces, depth).map { group in
            var mark = Item.Mark.bullet
            if isNumbered, let first = group.first, depth < first.path.count, case .listItem(let number) = first.path[depth].kind { mark = .number(number) }
            var inside = blocks(group, depth + 1)
            if case .text(var text)? = inside.first, let box = String(text.characters.prefix(4)).prefixMatch(of: /\[([ xX])\](?:\s|$)/) {
                mark = .task(isDone: box.output.1 != " ")
                text.removeSubrange(text.startIndex..<text.characters.index(text.startIndex, offsetBy: box.output.0.count))
                inside[0] = .text(text)
            }
            return Item(mark: mark, blocks: inside)
        }
    }

    private static func table(_ pieces: ArraySlice<Piece>, _ depth: Int, _ columns: [PresentationIntent.TableColumn]) -> Table {
        let rows = groups(pieces, depth).map { row in
            var cells = [AttributedString](repeating: AttributedString(), count: columns.count)
            for piece in row where depth + 1 < piece.path.count {
                guard case .tableCell(let column) = piece.path[depth + 1].kind, cells.indices.contains(column) else { continue }
                var text = piece.text
                if let picture = piece.picture { text.link = fileLink(picture) }
                cells[column] += text
            }
            return cells
        }
        return Table(sides: columns.map { $0.alignment == .center ? .center : $0.alignment == .right ? .right : .left }, rows: rows)
    }
}

private extension AttributedString {
    var trimmed: AttributedString {
        var text = self
        while let last = text.characters.last, last.isWhitespace { text.characters.removeLast() }
        while let first = text.characters.first, first.isWhitespace { text.characters.removeFirst() }
        return text
    }
}

// MARK: Links to files

extension FilePath {
    private static let scheme = "mycrew-file"

    /// Only understood inside this app; nothing outside can open one.
    var url: URL? {
        var parts = URLComponents()
        (parts.scheme, parts.host) = (Self.scheme, "open")
        parts.queryItems = [URLQueryItem(name: "path", value: written)]
        return parts.url
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme, let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value else { return nil }
        self = FilePath(text) ?? FilePath(path: text)
    }
}
