import CrewKit
import SwiftUI

/// One chat with its floating title and composer. Also the empty chat a new session starts in.
struct ChatView: View {
    @ObservedObject var chat: ChatModel
    var bot: Bot?
    /// A worker's chat beside or over the one it works for: nothing can be written, and the page around it has the title.
    var isViewOnly = false
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @AppStorage(Preference.chatScale) private var chatScale = ChatScale.normal
    @StateObject private var pinch = ChatPinch()
    @Environment(\.zoom) private var zoom
    @Environment(\.dynamicTypeSize) private var systemSize
    @Environment(\.accessibilityReduceMotion) private var isStill
    @ViewState private var position = ScrollPosition(edge: .bottom)
    @ViewState private var isAtBottom = true
    @ViewState private var isScrolling = false
    /// The message a quote just jumped to.
    @ViewState private var marked: String?
    /// Without the keyboard. A question leaves 270 of it to the title, its own buttons and the text field.
    @ViewState private var height: CGFloat = 800

    private var summary: ChatSummary? { app.summary(chat.id) }
    private var isSignedOut: Bool { app.trouble == .domain || app.trouble == .kiroCrew }
    private var question: QuestionCard? { app.questions.first { $0.chatID == chat.id } }
    private var approval: ApprovalRequest? { isSignedOut ? nil : chat.timeline.approvals.first }

    private var title: Text {
        let name = (summary?.title).flatMap { $0.isEmpty ? nil : $0 } ?? chat.title
        return name.isEmpty ? Text("New session") : Text(verbatim: name)
    }

    private func plateState(_ bot: Bot) -> String {
        if !chat.timeline.approvals.isEmpty || question != nil || summary?.state == .waiting { return String(localized: "Needs you") }
        if chat.timeline.isRunning { return String(localized: "Working") }
        let date = app.date(of: bot)
        return date == .distantPast ? String(localized: "Idle") : String(localized: "Idle") + " · " + date.formatted(.relative(presentation: .numeric, unitsStyle: .narrow))
    }

    var body: some View {
        if isViewOnly { page } else {
            page.floatingTop {
                VStack(spacing: 8) {
                    TopBar(title: bot == nil ? title : nil, bot: bot, botState: bot.map(plateState), isWorking: chat.timeline.isRunning)
                    if !isSignedOut, TroubleBar.isNeeded(app) { TroubleBar().zoomPadding(.horizontal, Size.chatEdge).zoomFrame(maxWidth: Size.reading) }
                }
            }
        }
    }

    private var page: some View {
        transcript
            .safeAreaInset(edge: .bottom, spacing: 0) { bottom }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .background(theme.bg.ignoresSafeArea())
            .task { chat.reload() }
            .onDisappear { chat.quote = nil }
    }

    // MARK: Transcript

    private var transcript: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if chat.timeline.hasOlder {
                    Button { loadOlder() } label: { if chat.isLoadingOlder { ProgressView() } else { Text("Load earlier messages") } }
                        .buttonStyle(CrewButton(.text))
                        .zoomFrame(maxWidth: .infinity)
                }
                let items = chat.timeline.items, places = Places(items, isRunning: chat.timeline.isRunning, isBot: bot != nil)
                ForEach(items) { item in
                    if let day = places.days[item.id] { DayLine(date: day) }
                    // One view for each item, or its parts would each say where they are.
                    VStack(alignment: .leading, spacing: 0) {
                        ItemView(item: item, chat: chat, bot: bot, isLive: places.live.contains(item.id), endsTurn: places.ends.contains(item.id), jump: jump)
                    }
                        .background(marked == item.id ? theme.accentSubtle : .clear, in: .rect(cornerRadius: Radius.message))
                        .background { if pinch.percent != nil { place(of: item.id) } }
                        .id(item.id)
                }
                if !chat.timeline.streaming.isEmpty { ReplyView(text: chat.timeline.streaming, isStreaming: true, bot: bot) }
                if isThinking { thinking }
                ForEach(chat.timeline.outgoing) { OutgoingView(message: $0, chat: chat, bot: bot, jump: jump) }
                if canRepeat { Button("Try again") { chat.repeatLast() }.buttonStyle(CrewButton(.quiet)).zoomPadding(.top, 8) }
                options
            }
            .environment(\.zoom, zoom * ChatScale.factor(pinch.percent ?? chatScale))
            // In a bot's chat a long press on the bubble has the menu instead.
            .environment(\.quoteText, quotePart)
            // A short file name starts in the folder the agent works in.
            .environment(\.openURL, OpenURLAction { [app, project = summary?.project] url in
                guard let file = FilePath(url: url) else { return url.mayOpen ? .systemAction : .discarded }
                app.openedFile = file.resolved(in: project)
                return .handled
            })
            .zoomPadding(.horizontal, Size.chatEdge)
            .zoomPadding(.vertical, 8)
            .zoomFrame(maxWidth: Size.reading)
            .zoomFrame(maxWidth: .infinity)
            .belowFloatingTop()
        }
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.top, for: .alignment)
        .scrollPosition($position)
        .scrollDisabled(pinch.isPinching)
        .onAppear { pinch.find = { position.scrollTo(id: $0, anchor: .center) } }
        .gesture(PinchGesture(pinch: pinch, percent: chatScale) { chatScale = $0 })
        .gesture(TwoFingerDoubleTap { y, scroller in pinch.reset(at: y, in: scroller, from: chatScale) { chatScale = $0 } })
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollDismissesKeyboard(.interactively)
        .onScrollPhaseChange { _, phase in isScrolling = phase == .interacting || phase == .decelerating }
        .onScrollGeometryChange(for: Extent.self, of: Extent.init) { old, new in
            // New text, a card or the keyboard moves the end away: follow it. Only the person's own scrolling lets go.
            if !isScrolling, pinch.percent == nil, isAtBottom, !new.sameSize(as: old) { position.scrollTo(edge: .bottom) } else { isAtBottom = new.isAtEnd }
        }
        .onChange(of: chat.timeline.outgoing.count) { old, new in if new > old { position.scrollTo(edge: .bottom) } }
        .onChange(of: chat.timeline.isLoaded) { position.scrollTo(edge: .bottom) }
        .overlay { placeholder.belowFloatingTop() }
        .overlay {
            if let percent = pinch.percent {
                Text(verbatim: "\(percent) %").style(.title).foregroundStyle(theme.textStrong).monospacedDigit()
                    .zoomPadding(.horizontal, 18).zoomFrame(minHeight: Size.tap).glass(.capsule)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .accessibilityIdentifier("chat-scale")
            }
        }
        .animation(Motion.leave, value: pinch.percent == nil)
        .overlay(alignment: .bottom) {
            if !isAtBottom {
                FloatingButton("Go to the end", "arrow-down", size: 40) { withAnimation(Motion.fold) { position.scrollTo(edge: .bottom) } }
                    .zoomPadding(.bottom, 12)
                    .transition(.opacity)
            }
        }
    }

    private func place(of item: String) -> some View {
        Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pinch.report($0, of: item) }
    }

    private var quotePart: (@MainActor (String) -> Void)? {
        if bot != nil || chat.owner != nil { return nil }
        return { [chat] in chat.quote(part: $0) }
    }

    private var isThinking: Bool {
        chat.timeline.isRunning && !chat.timeline.isStopping && chat.timeline.approvals.isEmpty && question == nil && chat.silence != .none
    }

    private var thinking: some View {
        VStack(alignment: .leading, spacing: 4) {
            ThinkingRow()
            if chat.silence == .long {
                Text("No new output for a while. Keep waiting, or stop it if it seems stuck.").style(.note)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("Quiet for \(Self.length(from: chat.lastOutput, to: context.date))").style(.note)
                }
            }
        }
        .foregroundStyle(theme.muted)
        .zoomPadding(.vertical, 8)
    }

    static func length(from start: Date, to end: Date) -> String {
        Duration.seconds(max(0, end.timeIntervalSince(start)).rounded(.down)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
    }

    private var canRepeat: Bool {
        guard case .message(let last)? = chat.timeline.items.last else { return false }
        return last.role == .error && !chat.timeline.isRunning && chat.timeline.outgoing.isEmpty && chat.owner == nil && app.canAct
    }

    private func loadOlder() {
        let first = chat.timeline.items.first?.id
        Task {
            await chat.loadOlder()
            if let first { position.scrollTo(id: first, anchor: UnitPoint(x: 0.5, y: 0.14)) }
        }
    }

    private func jump(_ quote: Quote) {
        guard let target = chat.timeline.items.first(where: { $0.id == quote.messageID })?.id else { return chat.show(.quoteGone) }
        withAnimation(isStill ? nil : Motion.fold) { position.scrollTo(id: target, anchor: .center) }
        marked = target
        Task {
            try? await Task.sleep(for: .seconds(1))
            withAnimation(Motion.leave) { marked = nil }
        }
    }

    @ViewBuilder private var placeholder: some View {
        if chat.isNew {
            VStack(spacing: 8) {
                Text("Where should we start?").style(.start).foregroundStyle(theme.textStrong).accessibilityAddTraits(.isHeader)
                Text("Describe a task. Your Mac does the work.").style(.body).foregroundStyle(theme.muted)
            }
            .multilineTextAlignment(.center)
            .zoomPadding(.horizontal, 24)
            .zoomPadding(.top, systemSize.isAccessibilitySize ? 0 : 126)
        } else if chat.timeline.items.isEmpty, chat.timeline.outgoing.isEmpty, chat.timeline.streaming.isEmpty {
            if chat.isMissing {
                Hint(title: "This session no longer exists")
            } else if chat.timeline.isLoaded {
                if let bot, !chat.timeline.isRunning, !bot.about.isEmpty { Text(verbatim: bot.about).style(.body).foregroundStyle(theme.muted).multilineTextAlignment(.center).zoomPadding(24) }
            } else if chat.loadFailed {
                if app.trouble == nil { Hint(title: "The chat couldn't be loaded", action: "Try again") { chat.reload() } }
            } else { LoadingRows().zoomFrame(maxWidth: Size.reading) }
        }
    }

    /// What the last reply offers. A newer message of the person's own has answered it.
    private var offered: [String] {
        for case .message(let message) in chat.timeline.items.reversed() {
            switch message.role {
            case .user: return []
            case .assistant: return message.options.isEmpty ? summary?.options ?? [] : message.options
            default: continue
            }
        }
        return []
    }

    @ViewBuilder private var options: some View {
        let options = offered
        if !options.isEmpty, !chat.timeline.isRunning, chat.timeline.outgoing.isEmpty, chat.owner == nil, app.canAct {
            VStack(spacing: 6) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    Button { chat.send(option: option) } label: {
                        Text(verbatim: option).style(.card).foregroundStyle(theme.text).multilineTextAlignment(.leading)
                            .zoomPadding(.horizontal, 12)
                            .zoomFrame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading)
                            .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(theme.border) }
                    }
                    .buttonStyle(RowButton(radius: Radius.option))
                }
            }
            .zoomPadding(.vertical, 8)
        }
    }

    // MARK: Below the transcript

    @ViewBuilder private var bottom: some View {
        if isViewOnly { ViewOnly(chat: chat.id).zoomPadding(.horizontal, 12).zoomPadding(.bottom, 4) } else { controls }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if let note = chat.note { NoteView(note: note) }
            // A card from before the sign-in ran out is not answered blindly: it comes back from the server afterwards.
            if isSignedOut { SignInCard().transition(appear) } else if let approval {
                ApprovalCard(request: approval, count: chat.timeline.approvals.count, chat: chat).id(approval.id).transition(appear)
            } else if let question {
                QuestionView(card: question, chat: chat, room: max(96, height - 270 * zoom)).id(question.id).transition(appear)
            } else if let worker = app.waitingWorker(of: chat.id) {
                WorkerCard(worker: worker, chat: app.chat(worker.id), room: max(96, height - 270 * zoom)).id(worker.id).transition(appear)
            } else if summary?.needsMac == true { Notice(text: Text("Answer this one on your Mac")) }
            if let owner = chat.owner {
                Notice(text: app.ownerName(owner).map { Text("This chat belongs to \($0)") } ?? Text("This chat belongs to a conductor that is closed")).accessibilityIdentifier("read-only")
            } else if approval == nil { Composer(chat: chat, bot: bot, jump: jump).transition(.opacity) }
        }
        .zoomPadding(.horizontal, Size.chatEdge)
        .zoomPadding(.bottom, 4)
        .zoomFrame(maxWidth: Size.reading)
        .zoomFrame(maxWidth: .infinity)
        .animation(Motion.appear, value: approval)
        .animation(Motion.appear, value: question)
        .animation(Motion.appear, value: isSignedOut)
        .animation(Motion.leave, value: chat.note)
    }

    private var appear: AnyTransition {
        .asymmetric(insertion: isStill ? .opacity : .opacity.combined(with: .offset(y: 12)), removal: .opacity.animation(Motion.leave))
    }
}

/// What depends on an item's neighbours.
private struct Places {
    /// The last reply of a finished turn has time, quote and copy below it.
    var ends: Set<String> = []
    /// Steps of the turn that is running stand open.
    var live: Set<String> = []
    /// A new stretch of a bot's chat starts with its time.
    var days: [String: Date] = [:]

    init(_ items: [ChatTimeline.Item], isRunning: Bool, isBot: Bool) {
        var reply: String?
        var turn: [String] = []
        var last: Date?
        for item in items {
            turn.append(item.id)
            guard case .message(let message) = item else { continue }
            switch message.role {
            case .user:
                if let reply { ends.insert(reply) }
                (reply, turn) = (nil, [])
                if isBot, let date = message.date, last.map({ date.timeIntervalSince($0) > 300 }) ?? true { days[item.id] = date }
            case .assistant: reply = item.id
            default: break
            }
            last = message.date ?? last
        }
        if isRunning { live = Set(turn) } else if let reply { ends.insert(reply) }
    }
}

private struct DayLine: View {
    let date: Date
    @Environment(\.theme) private var theme

    var body: some View {
        let format = Date.FormatStyle(date: .omitted, time: .shortened)
        Group {
            if Calendar.current.isDateInToday(date) { Text("Today, \(date.formatted(format))") } else if Calendar.current.isDateInYesterday(date) {
                Text("Yesterday, \(date.formatted(format))")
            } else { Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()) }
        }
        .style(.day)
        .foregroundStyle(theme.muted)
        .zoomFrame(maxWidth: .infinity)
        .zoomPadding(.top, 12)
        .zoomPadding(.bottom, 7)
    }
}

private struct Extent: Equatable {
    let isAtEnd: Bool, content: CGFloat, inset: CGFloat, height: CGFloat
    init(_ geometry: ScrollGeometry) {
        (content, inset, height) = (geometry.contentSize.height, geometry.contentInsets.bottom, geometry.containerSize.height)
        isAtEnd = geometry.visibleRect.maxY >= content + inset - Size.tap
    }
    func sameSize(as other: Extent) -> Bool { content == other.content && inset == other.inset && height == other.height }
}

private struct NoteView: View {
    let note: ChatModel.Note
    @Environment(\.theme) private var theme

    private var text: String {
        switch note {
        case .answeredElsewhere: String(localized: "Already answered on another device")
        case .questionClosed: String(localized: "The question has expired")
        case .allowed: String(localized: "Allowed")
        case .rejected: String(localized: "Rejected")
        case .stopFailed, .startFailed: String(localized: "That didn't work. Try again.")
        case .quoteGone: String(localized: "Can't jump there. The original message is no longer in this chat.")
        }
    }

    var body: some View {
        Text(verbatim: text).style(.note).foregroundStyle(theme.mutedOnGlass).multilineTextAlignment(.center)
            .zoomPadding(.horizontal, 14).zoomPadding(.vertical, 5)
            .glass(.rect(cornerRadius: Radius.plate))
            .onAppear { AccessibilityNotification.Announcement(text).post() }
    }
}

// MARK: The floating top

/// No bar: only the panel button and the title float over the chat. A bot has its face and name in the middle.
struct TopBar: View {
    var title: Text?
    var bot: Bot?
    var botState: String?
    var isWorking = false
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack(alignment: .top) {
            if app.isClean { spokenTitle } else if let bot { plate(bot) }
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 8) {
                    if !app.hasSidebar || app.place != .settings {
                        let needsYou = !app.showsLists && (app.sessionsWait || app.botsWait)
                        FloatingButton(app.showsLists ? "Hide sidebar" : "Show sidebar", "panel-left", isMarked: needsYou) { app.toggleLists() }
                            .accessibilityValue(needsYou ? Text("needs you") : Text(verbatim: ""))
                    }
                    if let title, !app.isClean { TitleCapsule(title: title).transition(.opacity) }
                    Spacer(minLength: 0)
                    if let chat = app.openChat {
                        let needsYou = !app.isPanelOpen && app.crewNeedsYou(chat)
                        FloatingButton(app.isPanelOpen ? "Close side panel" : "Open side panel", "panel-right", isMarked: needsYou) { app.togglePanel() }
                            .accessibilityValue(needsYou ? Text("needs you") : Text(verbatim: ""))
                    }
                }
            }
        }
        .zoomPadding(.leading, 12)
        // The gap to the panel beside it counts.
        .zoomPadding(.trailing, app.hasSidebar && app.isPanelOpen ? 4 : 12)
    }

    /// Not on screen, but VoiceOver still says where the person is.
    @ViewBuilder private var spokenTitle: some View {
        if let name = bot.map({ Text(verbatim: $0.name) }) ?? title {
            Color.clear.zoomFrame(width: 120, height: Size.tap).allowsHitTesting(false)
                .accessibilityElement().accessibilityLabel(name).accessibilityAddTraits(.isHeader).accessibilityIdentifier("title")
        }
    }

    private func plate(_ bot: Bot) -> some View {
        VStack(spacing: -4) {
            BotFace(bot: bot, isWorking: isWorking)
            VStack(spacing: 0) {
                Text(verbatim: bot.name).style(.plateName).foregroundStyle(theme.textStrong)
                if let botState { Text(verbatim: botState).style(.plateState).foregroundStyle(theme.mutedOnGlass) }
            }
            .lineLimit(1)
            .zoomPadding(.top, 6).zoomPadding(.horizontal, 20).zoomPadding(.bottom, 5)
            .zoomFrame(minWidth: 112)
            .glass(.rect(cornerRadius: Radius.plate))
        }
        .zoomPadding(.horizontal, 52)
        .zoomFrame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("title")
    }
}
