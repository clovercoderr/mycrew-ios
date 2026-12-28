import CrewKit
import SwiftUI

struct BotsList: View {
    let search: String
    @EnvironmentObject private var app: AppModel

    private var rows: [Bot] {
        let all = app.bots.sorted { app.date(of: $0) > app.date(of: $1) }
        return search.isEmpty ? all : all.filter { $0.name.localizedStandardContains(search) }
    }

    var body: some View {
        let rows = rows
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(rows) { bot in
                    let isSelected = app.place == .bot(bot.id)
                    Button { app.show(.bot(bot.id)) } label: { BotRow(bot: bot, summary: app.summary(bot.chatID), isSelected: isSelected) }
                        .buttonStyle(RowButton(isSelected: isSelected))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .zoomPadding(.horizontal, 8)
            .zoomPadding(.bottom, 12)
        }
        .overlay { if rows.isEmpty { empty } }
        .refreshable { await app.refresh() }
    }

    @ViewBuilder private var empty: some View {
        if !search.isEmpty { Hint(title: "Nothing found") } else if app.hasLoaded, app.outdated.isEmpty {
            Hint(title: "No bots yet", text: "Create bots in Kiro Crew on your Mac.")
        } else if app.listFailed || !app.outdated.isEmpty {
            Hint(title: "Bots couldn't be loaded", action: "Try again") { Task { await app.refresh() } }
        } else if app.trouble == nil { LoadingRows(height: 52) }
    }
}

private struct BotRow: View {
    let bot: Bot
    let summary: ChatSummary?
    let isSelected: Bool
    @Environment(\.theme) private var theme

    private var state: ChatSummary.State { summary?.state ?? (bot.isRunning ? .running : .done) }
    private var last: String { ((summary?.lastMessage).flatMap { $0.isEmpty ? nil : $0 } ?? bot.lastMessage).firstPlainLine }
    private var spoken: String {
        let word = state == .waiting ? String(localized: "needs you") : state == .running ? String(localized: "working") : ""
        return [bot.name, word, last].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var workingDot: some View {
        ZStack {
            Circle().fill(theme.bgElevated).zoomFrame(width: 14, height: 14)
            Circle().fill(theme.ok).zoomFrame(width: 10, height: 10)
        }
        .zoomOffset(x: 3, y: 3)
    }

    var body: some View {
        let quiet = isSelected ? theme.mutedOnSelected : theme.muted
        HStack(spacing: 10) {
            BotFace(bot: bot, isWorking: state == .running).overlay(alignment: .bottomTrailing) {
                if state == .running { workingDot }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: bot.name).style(.rowTitle).foregroundStyle(theme.isDark ? theme.textStrong : theme.text)
                Text(verbatim: last.isEmpty ? bot.about : last).style(.row).foregroundStyle(quiet)
            }
            Spacer(minLength: 0)
            if state == .waiting {
                Circle().fill(theme.warn).zoomFrame(width: 8, height: 8)
                Text("Needs you").style(.row).foregroundStyle(quiet).fixedSize()
            }
        }
        .lineLimit(1)
        .zoomPadding(.leading, 14).zoomPadding(.trailing, 12)
        .zoomFrame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
    }
}

/// A bot has one lasting chat. It is created the first time somebody opens it.
struct BotChatView: View {
    let id: String
    @EnvironmentObject private var app: AppModel
    @ViewState private var hasFailed = false

    var body: some View {
        if let bot = app.bots.first(where: { $0.id == id }) {
            if let chat = bot.chatID {
                ChatView(chat: app.chat(chat), bot: bot)
            } else {
                Group {
                    if hasFailed { Hint(title: "The chat couldn't be opened", action: "Try again") { hasFailed = false } } else {
                        ProgressView().task {
                            do { _ = try await app.threadID(of: bot) } catch {
                                app.note(error)
                                hasFailed = true
                            }
                        }
                    }
                }
                .zoomFrame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { TopBar(title: nil, bot: bot, botState: nil) }
            }
        }
    }
}
