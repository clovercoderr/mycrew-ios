import CrewKit
import SwiftUI

extension Quote {
    var shownName: String { isOwn ? String(localized: "You") : author.isEmpty ? "Kiro Crew" : author }
    var shownTime: String { date.map { " · " + $0.formatted(date: .omitted, time: .shortened) } ?? "" }
}

/// Under a message: when, quote, copy. The order mirrors with the side the message stands on.
struct MessageActions: View {
    let message: ChatMessage
    @ObservedObject var chat: ChatModel
    let bot: Bot?
    let isOwn: Bool
    @Environment(\.theme) private var theme
    @ViewState private var isQuoted = false

    var body: some View {
        HStack(spacing: 0) {
            if !isOwn { time.zoomPadding(.trailing, 4) }
            if chat.owner == nil { Button(action: quote) {
                if isQuoted {
                    HStack(spacing: 6) {
                        Icon("check", 14).foregroundStyle(theme.ok)
                        Text("Quoted").style(.small)
                    }
                    .zoomPadding(.horizontal, 10)
                    .zoomFrame(minHeight: 28)
                    .background(theme.bgHover, in: .rect(cornerRadius: Radius.small))
                } else { Icon("quote", 16) }
            }
            .buttonStyle(IconButton(width: 36))
            .accessibilityLabel(isQuoted ? "Quoted" : "Quote message") }
            CopyButton(text: message.plainText, label: "Copy message", width: 36)
            if isOwn { time.zoomPadding(.leading, 2) }
        }
        .foregroundStyle(theme.muted)
        .zoomFrame(maxWidth: .infinity, minHeight: 40, alignment: isOwn ? .trailing : .leading)
    }

    @ViewBuilder private var time: some View {
        if let date = message.date { Text(date, format: .dateTime.hour().minute()).style(.small) }
    }

    private func quote() {
        chat.quote(message, bot: bot)
        isQuoted = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            isQuoted = false
        }
    }
}

extension ChatModel {
    /// A selected part goes into the draft as normal text, below what is there already.
    func quote(part: String) {
        let lines = part.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }
        let above = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = (above.isEmpty ? "" : above + "\n\n") + lines.joined(separator: "\n") + "\n\n"
        wantsTyping += 1
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func quote(_ message: ChatMessage, bot: Bot?) {
        withAnimation(Motion.leave) { quote = Quote(message, author: message.role == .user ? String(localized: "You") : bot?.name ?? "Kiro Crew") }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

/// The quote waiting above the text field.
struct ComposerQuote: View {
    let quote: Quote
    let open: () -> Void
    let remove: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            Button(action: open) {
                HStack(spacing: 10) {
                    Capsule().fill(theme.accent).zoomFrame(width: 3)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Icon("quote", 12).foregroundStyle(theme.accentText)
                            Text("Quoting \(quote.shownName)").style(.smallStrong).foregroundStyle(theme.accentText)
                            Text(verbatim: quote.shownTime).style(.small).foregroundStyle(theme.muted).zoomPadding(.leading, -4)
                        }
                        Text(verbatim: quote.text.plainLines).style(.quote).foregroundStyle(theme.muted)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(IconButton(width: 0))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Quoting \(quote.shownName)\(quote.shownTime), \(quote.text.plainLines)"))
            .accessibilityAddTraits(.isButton)
            Button(action: remove) { Icon("x", 14).foregroundStyle(theme.muted) }.buttonStyle(IconButton()).accessibilityLabel("Remove quote")
        }
        .fixedSize(horizontal: false, vertical: true)
        .zoomPadding(.leading, 10)
        .zoomPadding(.vertical, 6)
        .background(theme.bgHover, in: .rect(cornerRadius: Radius.small))
    }
}

/// The quote inside a sent message.
struct SentQuote: View {
    let quote: Quote
    let jump: (Quote) -> Void
    @Environment(\.theme) private var theme
    @ViewState private var isOpen = false
    @ViewState private var height: CGFloat = 0
    @ScaledMetric(relativeTo: .subheadline) private var standard = Size.quoteHeight
    @Environment(\.zoom) private var zoom
    private var limit: CGFloat { standard * zoom }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Capsule().fill(theme.accent).zoomFrame(width: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Button { jump(quote) } label: {
                        HStack(spacing: 6) {
                            Icon("quote", 12).foregroundStyle(theme.accentText)
                            Text(verbatim: quote.shownName).style(.smallStrong).foregroundStyle(theme.accentText)
                            Text(verbatim: quote.shownTime).style(.small).foregroundStyle(theme.muted).zoomPadding(.leading, -4)
                        }
                        .lineLimit(1)
                        .contentShape(.rect)
                    }
                    .buttonStyle(IconButton(width: 0, height: 20))
                    text
                }
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
            if height > limit + 1 {
                Button(isOpen ? "Show less" : "Show more") { withAnimation(Motion.theme) { isOpen.toggle() } }.buttonStyle(CrewButton(.text)).zoomPadding(.leading, -3)
            }
        }
        .zoomPadding(.horizontal, 12)
        .zoomPadding(.vertical, 6)
        .frame(minWidth: 256, alignment: .leading)
        .background(theme.bg, in: .rect(cornerRadius: Radius.small))
        .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(theme.border) }
    }

    private var isCut: Bool { height > limit + 1 && !isOpen }

    private var text: some View {
        ScrollView {
            InlineText(line: quote.text.fencesAsCode, style: .quote, look: TextLook(text: theme.muted, strong: theme.textStrong, link: theme.accentText, codeBackground: theme.bgElevated))
                .environment(\.quoteText, nil)
                .allowsHitTesting(false)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollDisabled(!isOpen)
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: height == 0 ? nil : isOpen ? min(height, limit * 2.7) : min(height, limit))
        .mask {
            LinearGradient(stops: [.init(color: .black, location: isCut ? 0.6 : 1), .init(color: isCut ? .clear : .black, location: 1)], startPoint: .top, endPoint: .bottom)
        }
    }
}
