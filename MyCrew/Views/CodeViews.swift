import SwiftUI

struct CodeBlock: View {
    let name: String
    let code: String
    let limit: Int
    @Environment(\.theme) private var theme
    @ViewState private var showsAll = false

    var body: some View {
        let lines = code.components(separatedBy: "\n")
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Group { if name.isEmpty { Text("Code") } else { Text(verbatim: name) } }.style(.note).foregroundStyle(theme.muted).lineLimit(1)
                Spacer()
                CopyButton(text: code)
            }
            .zoomPadding(.leading, 14)
            .background(theme.bgAccent)
            theme.border.zoomFrame(height: 1)
            CodeLines(lines: Array(lines.prefix(limit)), isDiff: isDiff)
            if lines.count > limit { Button("Show all") { showsAll = true }.buttonStyle(CrewButton(.text)) }
        }
        .clipShape(.rect(cornerRadius: Radius.message))
        .overlay { RoundedRectangle(cornerRadius: Radius.message).strokeBorder(theme.border).allowsHitTesting(false) }
        .sheet(isPresented: $showsAll) { SheetPage(title: name, copy: code) { CodeLines(lines: lines, isDiff: isDiff) }.themed(theme) }
    }

    private var isDiff: Bool { name.lowercased().hasPrefix("diff") }
}

struct CodeLines: View {
    let lines: [String]
    var isDiff = false
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView(.horizontal) {
            Text(lines.enumerated().reduce(into: AttributedString()) { text, item in
                var line = AttributedString((item.offset == 0 ? "" : "\n") + item.element)
                if isDiff, item.element.hasPrefix("+") { line.foregroundColor = theme.diffAddText }
                if isDiff, item.element.hasPrefix("-") { line.foregroundColor = theme.dangerText }
                text += line
            })
            .style(.code)
            .foregroundStyle(theme.text)
            .textSelection(.enabled)
            .fixedSize()
            .zoomPadding(.horizontal, 14)
            .zoomPadding(.vertical, 8)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

struct CopyButton: View {
    let text: String
    var label: LocalizedStringKey = "Copy code"
    var width: CGFloat = Size.tap
    @Environment(\.theme) private var theme
    @ViewState private var isCopied = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            isCopied = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                isCopied = false
            }
        } label: { Icon(isCopied ? "check" : "copy", 16).foregroundStyle(isCopied ? theme.ok : theme.muted) }
        .buttonStyle(IconButton(width: width))
        .accessibilityLabel(isCopied ? "Copied" : label)
    }
}

/// Everything that was too long for its place in the chat.
struct SheetPage<Content: View>: View {
    let title: String
    var copy: String?
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                FloatingButton("Close", "x") { dismiss() }
                if !title.isEmpty { TitleCapsule(title: Text(verbatim: title)) }
                Spacer(minLength: 0)
                if let copy { CopyButton(text: copy) }
            }
            .zoomPadding(12)
            ScrollView { content.zoomFrame(maxWidth: .infinity, alignment: .leading).zoomPadding(.vertical, 12) }
        }
        .background(theme.bg.ignoresSafeArea())
    }
}
