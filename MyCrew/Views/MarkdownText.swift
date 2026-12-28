import CrewKit
import SwiftUI

/// A whole message. See `Markdown` for what it understands.
struct MarkdownText: View {
    let text: String
    var isStreaming = false
    /// What a person typed: no marks for the app in it, and its line breaks stay.
    var isOwn = false
    var look: TextLook?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(MessageParts.of(text, isStreaming: isStreaming, isOwn: isOwn).enumerated()), id: \.offset) { _, part in
                switch part {
                case .blocks(let blocks): BlockStack(blocks: blocks, look: look ?? TextLook(theme), codeLimit: isStreaming ? .max : Size.codeLines)
                case .widget(let title): WidgetCard(title: title)
                }
            }
        }
        // Text that still grows would lose the selection with every word.
        .transformEnvironment(\.quoteText) { if isStreaming { $0 = nil } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(isOwn ? "own" : isStreaming ? "streaming" : "reply")
    }
}

/// Reading Markdown takes a moment, and lists ask again whenever they scroll.
@MainActor private final class MessageParts {
    enum Part { case blocks([Markdown.Block]), widget(String) }

    private static let cache: NSCache<NSString, MessageParts> = {
        let cache = NSCache<NSString, MessageParts>()
        cache.countLimit = 300
        return cache
    }()
    private let parts: [Part]
    private init(_ parts: [Part]) { self.parts = parts }

    static func of(_ text: String, isStreaming: Bool, isOwn: Bool) -> [Part] {
        let key = "\(isStreaming)\(isOwn)\(text)" as NSString
        if let known = cache.object(forKey: key) { return known.parts }
        let parts: [Part] = isOwn ? [.blocks(Markdown(text, isOwn: true).blocks)] : ReplyText(text, isStreaming: isStreaming).parts.map {
            switch $0 {
            case .markdown(let text): .blocks(Markdown(text).blocks)
            case .widget(let title): .widget(title)
            }
        }
        cache.setObject(MessageParts(parts), forKey: key)
        return parts
    }
}

private struct BlockStack: View {
    let blocks: [Markdown.Block]
    let look: TextLook
    var codeLimit = Size.codeLines
    var gap: CGFloat = 10
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: gap) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                view(of: block).zoomPadding(.top, index > 0 && block.isHeading ? 12 : 0)
            }
        }
    }

    private var quoted: TextLook {
        var look = look
        if look.text == theme.text { look.text = theme.muted }
        look.isSlanted = true
        return look
    }

    // Lists and quotes hold blocks again, so the type has to end somewhere.
    private func view(of block: Markdown.Block) -> AnyView {
        switch block {
        case .text(let text): AnyView(InlineText(text, style: .body, look: look))
        case .heading(let level, let text): AnyView(InlineText(text, style: .heading(level), look: level > 5 ? look : look.asStrong).accessibilityAddTraits(.isHeader))
        case .code(let name, let code): AnyView(CodeBlock(name: name, code: code, limit: codeLimit))
        case .list(let items): AnyView(ListBlock(items: items, look: look))
        case .quote(let blocks):
            AnyView(BlockStack(blocks: blocks, look: quoted)
                .zoomPadding(.leading, 15)
                .overlay(alignment: .leading) { Capsule().fill(theme.accent).zoomFrame(width: 3) })
        case .table(let table): AnyView(TableView(table: table, look: look))
        case .rule: AnyView(theme.border.zoomFrame(height: 1).zoomPadding(.vertical, 6).accessibilityHidden(true))
        case .picture(let file, let label): AnyView(AttachmentView(file: file, label: label))
        }
    }
}

private extension Markdown.Block {
    var isHeading: Bool { if case .heading = self { true } else { false } }
}

private struct ListBlock: View {
    let items: [Markdown.Item]
    let look: TextLook
    @Environment(\.theme) private var theme

    /// All marks of one list are as wide as its last number, so the texts line up.
    private var widest: Int { items.reduce(0) { if case .number(let number) = $1.mark { max($0, number) } else { $0 } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    mark(item.mark)
                    BlockStack(blocks: item.blocks, look: look, gap: 5)
                }
            }
        }
        .zoomPadding(.leading, 4)
    }

    private var color: Color { look.text == theme.text ? theme.muted : look.text }

    @ViewBuilder private func mark(_ mark: Markdown.Item.Mark) -> some View {
        switch mark {
        case .bullet: Text(verbatim: "•").style(.body).foregroundStyle(color).zoomFrame(minWidth: 12).accessibilityHidden(true)
        case .number(let number):
            Text(verbatim: "\(widest).").style(.body).hidden()
                .overlay(alignment: .trailing) { Text(verbatim: "\(number).").style(.body).foregroundStyle(color).fixedSize() }
        case .task(let isDone):
            // As tall as a line of text, whatever its size.
            Text(verbatim: " ").style(.body).hidden().zoomFrame(minWidth: 16)
                .overlay { Image(systemName: isDone ? "checkmark.square.fill" : "square").style(.title).foregroundStyle(isDone ? theme.accent : color) }
                .accessibilityElement()
                .accessibilityLabel(isDone ? "Done" : "Not done")
        }
    }
}

/// A small program inside a reply. It needs the web page around it.
private struct WidgetCard: View {
    let title: String
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            Icon("laptop", 16).foregroundStyle(theme.muted)
            VStack(alignment: .leading, spacing: 0) {
                Group { if title.isEmpty { Text("Interactive card") } else { Text(verbatim: title) } }.style(.card).foregroundStyle(theme.textStrong)
                Text("Open on your Mac").style(.note).foregroundStyle(theme.muted)
            }
        }
        .zoomPadding(.horizontal, 14).zoomPadding(.vertical, 8)
        .zoomFrame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(theme.border) }
        .accessibilityElement(children: .combine)
    }
}
