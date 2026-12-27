import Foundation

/// A reply as the agent wrote it, taken apart into what people read and the marks that are meant for the app:
/// offered answers (`[OPTIONS: A | B]`), HTML comments and `<mcwidget>` blocks. Code is never touched.
public struct ReplyText: Sendable, Equatable {
    public enum Part: Sendable, Equatable { case markdown(String), widget(title: String) }

    public private(set) var parts: [Part] = []
    /// From the last mark, in the agent's order.
    public private(set) var options: [String] = []

    /// For copying and quoting.
    public var plain: String {
        parts.map { part in
            switch part {
            case .markdown(let text): text
            case .widget(let title): title
            }
        }.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    /// `isStreaming`: the end may be half a table, half a link or half a mark. Such an end waits until it is whole.
    public init(_ source: String, isStreaming: Bool = false) {
        var lines: [String] = []
        var fence: String?
        // The end tag that is still looked for: of a comment or of a widget.
        var open: String?

        func flush() {
            let text = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !text.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(.markdown(text)) }
            lines = []
        }

        for line in source.components(separatedBy: "\n") {
            let bare = line.drop { $0 == " " || $0 == "\t" || $0 == ">" }
            if open == nil {
                if let mark = fence {
                    if bare.hasPrefix(mark), bare.trimmingCharacters(in: .whitespaces).allSatisfy({ $0 == mark.first }) { fence = nil }
                    lines.append(line)
                    continue
                }
                if let match = bare.prefixMatch(of: /`{3,}(?=[^`]*$)|~{3,}/) {
                    fence = String(match.output)
                    lines.append(line)
                    continue
                }
            }
            var rest = line, kept = "", hasCut = false
            while !rest.isEmpty {
                if let end = open {
                    hasCut = true
                    guard let close = rest.range(of: end) else { rest = ""; break }
                    rest = String(rest[close.upperBound...])
                    open = nil
                    continue
                }
                let masked = Self.withoutCode(rest, isOpenEnded: false)
                let comment = masked.range(of: "<!--"), widget = masked.range(of: "<mcwidget")
                guard let start = [comment, widget].compactMap({ $0 }).min(by: { $0.lowerBound < $1.lowerBound }) else { break }
                // Same length, so the places are the same.
                let offset = masked.distance(from: masked.startIndex, to: start.lowerBound)
                let index = rest.index(rest.startIndex, offsetBy: offset)
                kept += rest[..<index]
                hasCut = true
                if start == widget {
                    let tag = rest[index...]
                    let title = tag.firstMatch(of: /^<mcwidget[^>]*?\btitle="([^"]*)"/).map { String($0.output.1) } ?? ""
                    if !kept.trimmingCharacters(in: .whitespaces).isEmpty { lines.append(kept) }
                    kept = ""
                    flush()
                    parts.append(.widget(title: title))
                    open = "</mcwidget>"
                } else { open = "-->" }
                rest = String(rest[index...])
            }
            var whole = kept + rest
            if let (text, found) = Self.option(in: whole) {
                options = found
                whole = text
                hasCut = true
            }
            // A line that only held a mark leaves no gap.
            if hasCut, whole.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            lines.append(Self.withQuotedPicturePaths(whole))
        }
        if isStreaming, fence == nil, open == nil { Self.holdBack(&lines) }
        flush()
    }

    // MARK: Offered answers

    /// The line without its mark, and the answers in it. The grammar is `_RAW_OPTIONS_RE_LINE` in Kiro Crew's constants.py.
    static func option(in line: String) -> (String, [String])? {
        guard line.contains("[OPTION"),
              let match = line.firstMatch(of: /(?:^[ \t]*([`*_]{1,3}))?\[OPTIONS?:(.*)\](?:\([^\s()]*\))?([`*_]{0,3})[ \t]*$/),
              match.output.1 != nil || match.output.3.isEmpty else { return nil }
        let labels = match.output.2
        if match.output.1 == nil, withoutCode(line, isOpenEnded: false).range(of: "[OPTION") == nil { return nil }
        // The closing bracket must be the mark's own: `[OPTIONS: A | B then check arr[0]` is a sentence.
        var depth = 0
        var index = labels.startIndex
        while index < labels.endIndex {
            let next = labels.index(after: index)
            if labels[index] == "[" { depth += 1 } else if labels[index] == "]" {
                if depth > 0 { depth -= 1 } else if let after = labels[next...].first(where: { !$0.isWhitespace }), !"|,]".contains(after) { return nil }
            }
            index = next
        }
        let found = labels.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard depth == 0, !found.isEmpty else { return nil }
        return (String(line[..<match.range.lowerBound]).trimmingCharacters(in: .whitespaces), found)
    }

    // MARK: Lines

    /// The same line with everything between backticks blanked, at the same length.
    static func withoutCode(_ line: String, isOpenEnded: Bool) -> String {
        guard line.contains("`") else { return line }
        var signs = Array(line), index = 0
        while index < signs.count {
            guard signs[index] == "`" else { index += 1; continue }
            var end = index
            while end < signs.count, signs[end] == "`" { end += 1 }
            let length = end - index
            var search = end, close: Int?
            while search < signs.count {
                guard signs[search] == "`" else { search += 1; continue }
                var run = search
                while run < signs.count, signs[run] == "`" { run += 1 }
                if run - search == length { close = run; break }
                search = run
            }
            if let last = close ?? (isOpenEnded ? signs.count : nil) {
                for place in index..<last { signs[place] = " " }
                index = last
            } else { index = end }
        }
        return String(signs)
    }

    /// Agents write `![a](/My Files/b.png)`. Markdown wants a path with spaces in angle brackets.
    static func withQuotedPicturePaths(_ line: String) -> String {
        guard line.contains("](/") || line.contains("](~/"), !withoutCode(line, isOpenEnded: false).isEmpty else { return line }
        return line.replacing(/(\[[^\]\n]*\]\()([\/~][^()<>"\n]*? [^()<>"\n]*)\)/) { "\($0.output.1)<\($0.output.2)>)" }
    }

    // MARK: While it is still coming in

    private static func isDivider(_ line: String) -> Bool { line.contains("|") && line.wholeMatch(of: /\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*/) != nil }

    static func holdBack(_ lines: inout [String]) {
        // After a line break the lines above it are whole.
        let isWhole = lines.last?.isEmpty == true
        if isWhole { lines.removeLast() }
        guard let last = lines.last else { return }
        // A table shows once its second line is there, and then grows by whole rows.
        let start = (lines.lastIndex { $0.trimmingCharacters(in: .whitespaces).isEmpty } ?? -1) + 1
        if start < lines.count, let head = lines[start...].firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("|") }) {
            if !lines[head...].dropLast(isWhole ? 0 : 1).contains(where: isDivider) { lines.removeSubrange(head...); return }
            if !isWhole, last.trimmingCharacters(in: .whitespaces).hasPrefix("|") { lines.removeLast(); return }
        }
        // "-" below a line would make it a heading until the list item has its first word.
        if !last.isEmpty, last.allSatisfy({ "-=*+#>|`~0123456789. \t".contains($0) }) { lines.removeLast(); return }
        // Half a link, picture, mark or comment.
        let masked = withoutCode(last, isOpenEnded: true)
        if let match = masked.firstMatch(of: /(?:!?\[[^\]]{0,200}|!?\[[^\]]*\]\([^)]*|<(?:!(?:-(?:-.*)?)?|m[a-z]*[^>]*))$/) {
            lines[lines.count - 1] = String(last.prefix(masked.distance(from: masked.startIndex, to: match.range.lowerBound)))
        }
    }
}
