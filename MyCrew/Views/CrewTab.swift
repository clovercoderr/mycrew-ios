import CrewKit
import SwiftUI

/// Who works for the open chat right now. The finished ones are only counted.
struct CrewTab: View {
    @ObservedObject var chat: ChatModel
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    private var live: Crew { app.chats.crew(of: chat.id) }
    /// Asks the server again when one of them starts, stops or asks.
    private var news: String { live.active.map { "\($0.id) \($0.state) \($0.title)" }.sorted().joined(separator: "|") + (app.isConnected ? "" : "offline") }

    var body: some View {
        let crew = chat.crew?.with(live: live) ?? live
        Group {
            if crew.active.isEmpty {
                PanelHint(icon: "zap", title: "No crew at work", text: crew.finished > 0 ? Text("\(crew.finished) finished") : Text("When this chat hands work to others, you see them here."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(crew.active) { WorkerRow(worker: $0) }
                        if crew.finished > 0 { Text("\(crew.finished) finished").style(.note).foregroundStyle(theme.muted).zoomPadding(.top, 6) }
                    }
                    .zoomPadding(12)
                    .animation(Motion.fold, value: crew.active.map(\.id))
                }
            }
        }
        .task(id: news) {
            // Several at once are one question.
            try? await Task.sleep(for: .milliseconds(250))
            while !Task.isCancelled {
                if app.canAct { await chat.readCrew() }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

/// One card. All of it opens the worker's chat.
private struct WorkerRow: View {
    let worker: CrewWorker
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.isTight) private var isTight

    private var bot: Bot? { app.bot(of: worker.agent) }
    private var title: Text { worker.title.isEmpty ? Text("New session") : Text(verbatim: worker.title) }

    var body: some View {
        Button { withAnimation(Motion.step) { app.shownWorker = worker.id } } label: {
            HStack(alignment: .top, spacing: 10) {
                WorkerFace(id: worker.id, bot: bot, size: 36, isWorking: worker.state == .working)
                VStack(alignment: .leading, spacing: 0) {
                    if isTight {
                        name
                        WorkerState(state: worker.state)
                    } else {
                        HStack(spacing: 8) {
                            name
                            Spacer(minLength: 0)
                            WorkerState(state: worker.state).fixedSize().layoutPriority(1)
                        }
                    }
                    if bot != nil { title.style(.panelText).foregroundStyle(theme.text) }
                    let summary = worker.summary.firstPlainLine
                    if !summary.isEmpty || worker.computer != nil {
                        HStack(spacing: 0) {
                            if !summary.isEmpty { Text(verbatim: summary) }
                            // The name of the other computer is never cut.
                            if let computer = worker.computer { Text(verbatim: summary.isEmpty ? computer : " · " + computer).fixedSize() }
                        }
                        .style(.panelNote).foregroundStyle(theme.muted)
                    }
                }
                .lineLimit(1)
            }
            .zoomPadding(.vertical, 9).zoomPadding(.horizontal, 12)
            .zoomFrame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading)
            .background(theme.card, in: .rect(cornerRadius: Radius.option))
            .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(theme.border) }
        }
        .buttonStyle(RowButton(radius: Radius.option))
        // There is no chat here to open for work on another computer.
        .allowsHitTesting(worker.computer == nil)
        .accessibilityIdentifier("worker")
    }

    private var name: some View { (bot.map { Text(verbatim: $0.name) } ?? title).style(.rowTitle).foregroundStyle(theme.textStrong) }
}

private struct WorkerState: View {
    let state: CrewWorker.State
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 4) {
            switch state {
            case .approval: part("hand", "Needs approval")
            case .working:
                SpinningIcon(name: "loader", size: 12)
                Text("Working").style(.rowStatus)
            case .withConductor: part("clock", "Waiting on the main chat")
            case .interrupted: part("triangle-alert", "Interrupted")
            case .waiting, .done: part("circle-dot", "Not started")
            }
        }
        .foregroundStyle(state == .approval ? theme.warnText : state == .working ? theme.accentText : theme.muted)
    }

    @ViewBuilder private func part(_ icon: String, _ word: LocalizedStringKey) -> some View {
        Icon(icon, 12)
        Text(word).style(.rowStatus)
    }
}

// MARK: A worker's chat

/// Name and face over a worker's chat in the panel.
struct WorkerBar: View {
    let worker: String
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        let row = app.summary(worker), bot = app.bot(of: row?.agent ?? "")
        PanelBar(back: "Crew", spokenBack: "Back to Crew", act: goBack) {
            WorkerFace(id: worker, bot: bot, size: 24)
            (bot.map { Text(verbatim: $0.name) } ?? row?.shownTitle ?? Text(verbatim: app.chat(worker).title))
                .style(.rowTitle).foregroundStyle(theme.textStrong).lineLimit(1)
                .zoomPadding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func goBack() { withAnimation(Motion.step) { app.shownWorker = nil } }
}

/// A worker's chat over the whole screen of an iPhone.
struct WorkerPage: View {
    let worker: String
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        let row = app.summary(worker), bot = app.bot(of: row?.agent ?? "")
        ChatView(chat: app.chat(worker), isViewOnly: true)
            .floatingTop {
                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 8) {
                        FloatingButton("Back to Crew", "chevron-left", act: back)
                        HStack(spacing: 8) {
                            WorkerFace(id: worker, bot: bot, size: 26)
                            Text(verbatim: [bot?.name ?? "", row?.title ?? app.chat(worker).title].filter { !$0.isEmpty }.joined(separator: " · "))
                                .style(.title).foregroundStyle(theme.textStrong).lineLimit(1)
                        }
                        .zoomPadding(.leading, 10).zoomPadding(.trailing, 18)
                        .zoomFrame(minHeight: Size.tap)
                        .glass(.rect(cornerRadius: Radius.card))
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("title")
                        Spacer(minLength: 0)
                    }
                }
                .zoomPadding(.horizontal, 12)
            }
            .overlay(alignment: .leading) {
                Color.clear.contentShape(.rect).zoomFrame(width: 16).accessibilityHidden(true)
                    .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.predictedEndTranslation.width > 100 { back() } })
            }
            .accessibilityAction(.escape, back)
    }

    private func back() { withAnimation(Motion.drawer) { app.shownWorker = nil } }
}

/// In place of the text field: what is on screen is somebody else's work.
struct ViewOnly: View {
    let chat: String
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 8) {
            if app.summary(chat)?.needsApproval == true {
                HStack(spacing: 10) {
                    Icon("hand", 16).foregroundStyle(theme.warnText)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Needs your approval").style(.rowTitle).foregroundStyle(theme.textStrong)
                        Text("You answer it in the main chat.").style(.panelNote).foregroundStyle(theme.mutedOnGlass)
                    }
                    .zoomFrame(maxWidth: .infinity, alignment: .leading)
                    Button("Show") { withAnimation(Motion.drawer) { if app.hasSidebar { app.shownWorker = nil } else { app.closePanel() } } }
                        .buttonStyle(CrewButton(.main))
                }
                .zoomPadding(.leading, 12).zoomPadding(.trailing, 10).zoomPadding(.vertical, 10)
                .glass(.rect(cornerRadius: Radius.signIn))
            }
            HStack(spacing: 6) {
                Icon("eye", 13)
                Text("View only").style(.note)
            }
            .foregroundStyle(theme.muted)
            .zoomPadding(.vertical, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("read-only")
        }
    }
}

/// On a card in the main chat: which worker it comes from.
struct WorkerLine: View {
    let worker: ChatSummary
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        let bot = app.bot(of: worker.agent)
        HStack(spacing: 8) {
            WorkerFace(id: worker.id, bot: bot, size: 22)
            HStack(spacing: 0) {
                if let bot {
                    Text(verbatim: bot.name).style(.smallStrong).foregroundStyle(theme.textStrong).fixedSize()
                    Text(verbatim: " · ").style(.note)
                }
                worker.shownTitle.style(.note)
            }
        }
        .foregroundStyle(theme.text)
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("From \([bot?.name ?? "", worker.title].filter { !$0.isEmpty }.joined(separator: " · "))"))
    }
}
