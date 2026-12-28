import CrewKit
import SwiftUI

struct ItemView: View {
    let item: ChatTimeline.Item
    let chat: ChatModel
    let bot: Bot?
    let isLive: Bool
    let endsTurn: Bool
    let jump: (Quote) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        switch item {
        case .steps(let steps): StepsView(steps: steps, chat: chat, isLive: isLive)
        case .message(let message):
            switch message.role {
            case .user:
                VStack(spacing: 0) {
                    OwnMessage(text: message.text, attachments: message.attachments, quote: message.quote, bot: bot, jump: jump)
                        .contextMenu { if bot != nil { menu(message) } }
                    if bot == nil { MessageActions(message: message, chat: chat, bot: bot, isOwn: true) }
                }
            case .error:
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Icon("circle-alert", 12).foregroundStyle(theme.danger)
                    Text(verbatim: message.text).style(.body).foregroundStyle(theme.dangerText).textSelection(.enabled)
                }
                .zoomPadding(.vertical, 6)
            case .notice: Text(verbatim: message.text).style(.note).foregroundStyle(theme.muted).zoomPadding(.vertical, 6)
            default:
                ReplyView(text: message.text, attachments: message.attachments, changes: message.changes, bot: bot)
                    .contextMenu { if bot != nil { menu(message) } }
                if bot == nil, endsTurn { MessageActions(message: message, chat: chat, bot: bot, isOwn: false) }
            }
        }
    }

    @ViewBuilder private func menu(_ message: ChatMessage) -> some View {
        Button("Quote", image: .quote) { chat.quote(message, bot: bot) }
        Button("Copy", image: .copy) { UIPasteboard.general.string = message.plainText }
    }
}

struct ReplyView: View {
    let text: String
    var attachments: [Attachment] = []
    var changes: [FileChange] = []
    var isStreaming = false
    let bot: Bot?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !text.isEmpty {
                if bot == nil { MarkdownText(text: text, isStreaming: isStreaming) } else {
                    MarkdownText(text: text, isStreaming: isStreaming)
                        .zoomPadding(.horizontal, 14).zoomPadding(.vertical, 8)
                        .background(theme.bgHover, in: .rect(cornerRadius: Radius.message))
                        .zoomPadding(.trailing, 24)
                }
            }
            ForEach(changes) { FileChangeView(change: $0) }
            ForEach(attachments) { AttachmentView(file: FilePath(path: $0.path), label: $0.name) }
        }
        .zoomFrame(maxWidth: .infinity, alignment: .leading)
        .zoomPadding(.vertical, bot == nil ? 6 : 8)
    }
}

struct OwnMessage: View {
    let text: String
    let attachments: [Attachment]
    let quote: Quote?
    let bot: Bot?
    let jump: (Quote) -> Void
    @Environment(\.theme) private var theme

    /// On the accent colour of a bot's chat only its own foreground can be read.
    private var look: TextLook {
        bot == nil ? TextLook(theme) : TextLook(text: theme.accentFg, strong: theme.accentFg, link: theme.accentFg, codeBackground: theme.accentFg.opacity(0.15))
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.message)
        VStack(alignment: .trailing, spacing: 8) {
            ForEach(attachments) { AttachmentView(file: FilePath(path: $0.path), label: $0.name) }
            if !text.isEmpty || quote != nil {
                VStack(alignment: .leading, spacing: 8) {
                    if let quote { SentQuote(quote: quote, jump: jump) }
                    if !text.isEmpty { MarkdownText(text: text, isOwn: true, look: look) }
                }
                .foregroundStyle(bot == nil ? theme.text : theme.accentFg)
                .zoomPadding(.horizontal, 16).zoomPadding(.vertical, 8)
                .background(bot == nil ? theme.card : theme.accent, in: shape)
                .overlay { if bot == nil, theme.cardNeedsBorder { shape.strokeBorder(theme.border) } }
            }
        }
        .zoomPadding(.leading, bot == nil ? 0 : 24)
        .zoomFrame(maxWidth: .infinity, alignment: .trailing)
        .zoomPadding(.top, bot == nil ? 8 : 4).zoomPadding(.bottom, bot == nil ? 0 : 8)
    }
}

struct OutgoingView: View {
    let message: ChatTimeline.Outgoing
    let chat: ChatModel
    let bot: Bot?
    let jump: (Quote) -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            OwnMessage(text: message.text, attachments: message.attachments, quote: message.quote, bot: bot, jump: jump)
                .opacity(message.state == .sending ? 0.6 : 1)
            switch message.state {
            case .sending, .unconfirmed: EmptyView()
            case .queued: Text("Sends next").style(.small).foregroundStyle(theme.muted).zoomPadding(.top, 4)
            case .failed:
                HStack(spacing: 4) {
                    Icon("circle-alert", 12).foregroundStyle(theme.danger)
                    Text("Not sent").style(.small).foregroundStyle(theme.dangerText)
                    Button("Retry") { chat.retry(message) }.buttonStyle(CrewButton(.text)).disabled(!app.canAct)
                    Button("Discard") { chat.discard(message) }.buttonStyle(CrewButton(.text)).zoomPadding(.leading, -16)
                }
            }
        }
        .zoomFrame(maxWidth: .infinity, alignment: .trailing)
    }
}
