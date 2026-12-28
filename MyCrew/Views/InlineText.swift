import CrewKit
import SwiftUI

/// How text looks at the place where it stands. A quote or a bubble hands its own look to everything in it.
struct TextLook {
    var text, strong, link, codeBackground: Color
    var isSlanted = false

    init(text: Color, strong: Color, link: Color, codeBackground: Color) { (self.text, self.strong, self.link, self.codeBackground) = (text, strong, link, codeBackground) }
    init(_ theme: Palette) { self.init(text: theme.text, strong: theme.textStrong, link: theme.accentText, codeBackground: theme.bgElevated) }

    /// For headings.
    var asStrong: TextLook {
        var look = self
        look.text = strong
        return look
    }
}

/// Bold, italic, code and links inside one paragraph. The fonts are set piece by piece, because one font file holds all weights.
struct InlineText: View {
    let text: AttributedString
    let style: TextStyle
    let look: TextLook
    let side: Markdown.Table.Side
    @ScaledMetric private var size: CGFloat
    @ScaledMetric private var extra: CGFloat
    @Environment(\.theme) private var theme
    @Environment(\.quoteText) private var quote
    @Environment(\.zoom) private var zoom

    init(_ text: AttributedString, style: TextStyle, look: TextLook, side: Markdown.Table.Side = .left) {
        (self.text, self.style, self.look, self.side) = (text, style, look, side)
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relative)
        _extra = ScaledMetric(wrappedValue: style.extraLine, relativeTo: style.relative)
    }

    /// Markdown without blocks, for small places.
    init(line: String, style: TextStyle, look: TextLook) {
        self.init((try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(line), style: style, look: look)
    }

    var body: some View {
        if let quote { SelectableText(text: selectable, accent: UIColor(theme.accent), quote: quote).zoomPadding(.vertical, extra / 2) } else {
            Text(formatted).style(style).foregroundStyle(look.text)
                .multilineTextAlignment(side == .center ? .center : side == .right ? .trailing : .leading)
        }
    }

    private func font(_ kind: InlinePresentationIntent) -> UIFont {
        let isBold = kind.contains(.stronglyEmphasized)
        if kind.contains(.code) { return (isBold ? style.mono().bold() : style.mono()).uiFont((size - 1) * zoom) }
        // Italic inside a quote stands upright again.
        return (isBold ? style.bold() : style).uiFont(size * zoom, isSlanted: look.isSlanted != kind.contains(.emphasized))
    }

    private var formatted: AttributedString {
        var shown = text
        for run in text.runs {
            let kind = run.inlinePresentationIntent ?? []
            shown[run.range].inlinePresentationIntent = nil
            shown[run.range].font = Font(font(kind))
            if kind.contains(.stronglyEmphasized) { shown[run.range].foregroundColor = look.strong }
            if kind.contains(.strikethrough) { shown[run.range].strikethroughStyle = .single }
            if kind.contains(.code) { shown[run.range].backgroundColor = look.codeBackground }
            if run.link != nil { shown[run.range].foregroundColor = look.link }
        }
        return shown
    }

    /// The same look for a text view, which can select a part.
    private var selectable: NSAttributedString {
        let whole = NSMutableAttributedString(), lines = NSMutableParagraphStyle()
        lines.lineSpacing = extra * zoom
        lines.alignment = side == .center ? .center : side == .right ? .right : .natural
        for run in text.runs {
            let kind = run.inlinePresentationIntent ?? []
            var marks: [NSAttributedString.Key: Any] = [
                .font: font(kind), .foregroundColor: UIColor(kind.contains(.stronglyEmphasized) ? look.strong : look.text), .paragraphStyle: lines,
            ]
            if kind.contains(.strikethrough) { marks[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if kind.contains(.code) { marks[.backgroundColor] = UIColor(look.codeBackground) }
            if let link = run.link, link.mayOpen || FilePath(url: link) != nil {
                marks[.link] = link
                marks[.foregroundColor] = UIColor(look.link)
            }
            whole.append(NSAttributedString(string: String(text[run.range].characters), attributes: marks))
        }
        return whole
    }
}
