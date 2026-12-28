import CrewKit
import Network
import SwiftUI

/// The connection to one Mac and everything that is not inside a single chat.
@MainActor
final class AppModel: ObservableObject {
    /// Why nothing can be sent right now. The two sign-ins are never mixed up with "not reachable".
    enum Trouble: Equatable { case offline, domain, kiroCrew }
    /// The two lists beside the chat or in the drawer.
    enum List: Hashable { case sessions, bots }
    /// What fills the screen.
    enum Place: Hashable { case new, session(String), bot(String), settings }
    enum SignIn: String, Identifiable {
        case domain, kiroCrew
        var id: String { rawValue }
    }

    let gateway: Gateway
    let store: Store
    let themes: ThemeModel

    /// False until the Keychain has been read.
    @Published private(set) var isReady = false
    @Published private(set) var account: Gateway.Account?
    private(set) var base: URL?
    @Published private(set) var chats: [ChatSummary] = []
    @Published private(set) var bots: [Bot] = []
    @Published private(set) var questions: [QuestionCard] = []
    @Published private(set) var hasLoaded = false
    @Published private(set) var listFailed = false
    @Published private(set) var isConnected = false
    @Published private(set) var trouble: Trouble?
    /// Parts of the server's answers this version no longer understands.
    @Published private(set) var outdated: Set<String> = []
    @Published private(set) var version: String?
    @Published private(set) var macName: String?
    /// Transcripts with a message that matches the search.
    @Published private(set) var found: [String] = []

    @Published var list = List.sessions
    @Published private(set) var place = Place.new
    /// The app starts with it open. It has no meaning where the lists always show.
    @Published var showsDrawer = true { didSet { if showsDrawer { showsPanel = false } } }
    /// There is room for the lists beside the chat, so there is no drawer.
    @Published var hasSidebar = false { didSet { if hasSidebar != oldValue { showsPanel = false } } }
    /// There is room for the lists, the chat and its panel at the same time.
    @Published var hasRoomForAll = true
    /// The panel lies over the chat. It has no meaning where it stands beside it.
    @Published private(set) var showsPanel = false
    @Published private var panels: [String: PanelMemory] = [:]
    /// The worker whose chat is open in the panel, or over the whole screen on iPhone.
    @Published var shownWorker: String?
    /// The file that is open in the panel, or over the whole screen on iPhone.
    @Published var shownFile: FilePath?
    /// Put away by the person until they bring it back, also after a restart.
    @Published var hidesSidebar = UserDefaults.standard.bool(forKey: Preference.hidesSidebar) {
        didSet { UserDefaults.standard.set(hidesSidebar, forKey: Preference.hidesSidebar) }
    }
    @Published var signIn: SignIn?
    /// A file on the Mac that somebody tapped in a chat.
    @Published var openedFile: FilePath?

    private var open: [String: ChatModel] = [:]
    private var files: [String: FilesModel] = [:]
    private var live: Task<Void, Never>?
    private var offline: Task<Void, Never>?
    private var chatsRevision = 0
    private let network = NWPathMonitor()
    private var lastPath: String?

    init(themes: ThemeModel, gateway: Gateway = Gateway(), store: Store = Store()) {
        (self.themes, self.gateway, self.store) = (themes, gateway, store)
        network.pathUpdateHandler = { [weak self] path in
            let name = path.status == .satisfied ? path.availableInterfaces.first?.name ?? "" : nil
            Task { @MainActor in self?.networkChanged(to: name) }
        }
        network.start(queue: .main)
    }

    // MARK: Lists

    /// Bots have their own list, and a worker's chat belongs to its conductor or bot.
    var sessions: [ChatSummary] { chats.sessions(botChats: Set(bots.compactMap(\.chatID)), open: openChat) }
    func summary(_ chat: String?) -> ChatSummary? { chat.flatMap { id in chats.first { $0.id == id } }.map(chats.withWorkers) }
    func owner(of chat: String) -> String? { chats.first { $0.id == chat }?.owner }
    /// The next worker of this chat that needs the person.
    func waitingWorker(of chat: String) -> ChatSummary? { chats.workers(of: chat).first { $0.state == .waiting } }
    /// The name of a chat or bot that other chats belong to; nil when it is closed.
    func ownerName(_ chat: String) -> String? {
        if let bot = bots.first(where: { $0.chatID == chat }) { return bot.name }
        return chats.first { $0.id == chat }.map { $0.title.isEmpty ? String(localized: "New session") : $0.title }
    }
    var sessionsWait: Bool { sessions.contains { $0.state == .waiting } }
    var botsWait: Bool { bots.contains { summary($0.chatID)?.state == .waiting } }
    var canAct: Bool { trouble == nil && isConnected }

    // MARK: Places

    /// The settings have nothing to look at in peace, so the sidebar always shows beside them.
    var showsLists: Bool { hasSidebar ? place == .settings || !hidesSidebar && !(isPanelOpen && !hasRoomForAll) : showsDrawer }
    /// Only the chat and the buttons over it: the person put everything else away.
    var isClean: Bool { hasSidebar && !showsLists }
    func toggleLists() {
        if !hasSidebar { showsDrawer.toggle() } else if place != .settings {
            hidesSidebar = showsLists
            // Without room for both, the one asked for last stays.
            if !hidesSidebar, !hasRoomForAll { closePanel() }
        }
    }

    func show(_ new: Place) {
        if new != place { (shownWorker, shownFile) = (nil, nil) }
        place = new
        (showsDrawer, showsPanel) = (false, false)
        markSeen()
    }

    /// The chat on screen, if there is one.
    var openChat: String? {
        switch place {
        case .session(let id): id
        case .bot(let id): bots.first { $0.id == id }?.chatID
        case .new, .settings: nil
        }
    }

    // MARK: The panel of the open chat

    var isPanelOpen: Bool { openChat.map { hasSidebar ? panels[$0]?.isOpen == true : showsPanel } ?? false }
    var panelWidth: Double? { openChat.flatMap { panels[$0]?.width } ?? UserDefaults.standard.object(forKey: Preference.panelWidth) as? Double }
    /// Until somebody chooses: who works, and without workers the files.
    var panelTab: PanelTab { openChat.map { panels[$0]?.tab ?? (chats.crew(of: $0).active.isEmpty ? .files : .crew) } ?? .crew }

    func togglePanel() { if isPanelOpen { closePanel() } else { openPanel() } }

    func openPanel() {
        guard openChat != nil else { return }
        // The first tab stays the tab, whatever the crew does later.
        let tab = panelTab
        change { ($0.isOpen, $0.tab) = (hasSidebar || $0.isOpen, tab) }
        if !hasSidebar { (showsDrawer, showsPanel) = (false, true) }
    }

    func closePanel() {
        if hasSidebar { change { $0.isOpen = false } }
        (showsPanel, shownWorker, shownFile) = (false, nil, nil)
    }

    /// The Escape key: a worker's chat or a file first, then the panel or the drawer over the chat.
    func stepBack() {
        if shownWorker != nil || shownFile != nil { (shownWorker, shownFile) = (nil, nil) } else if showsPanel { closePanel() } else if !hasSidebar { showsDrawer = false }
    }

    func choose(_ tab: PanelTab) {
        (shownWorker, shownFile) = (nil, nil)
        withAnimation(Motion.tab) { change { $0.tab = tab } }
    }

    func openInPanel(_ file: FilePath) { withAnimation(UIDevice.isPhone ? Motion.drawer : Motion.step) { shownFile = file } }

    /// nil is the standard width.
    func setPanelWidth(_ width: Double?) {
        change { $0.width = width }
        UserDefaults.standard.set(width, forKey: Preference.panelWidth)
    }

    private func change(_ edit: (inout PanelMemory) -> Void) {
        guard let chat = openChat else { return }
        var panel = panels[chat] ?? PanelMemory()
        edit(&panel)
        panels[chat] = panel
        store.setPanel(panel, for: chat)
    }

    /// A worker of this chat asks for an approval, which only the person can give.
    func crewNeedsYou(_ chat: String) -> Bool { chats.workers(of: chat).contains(where: \.needsApproval) }

    /// The bot that does a worker's work. Most workers are no bot and have no name of their own.
    func bot(of agent: String) -> Bot? { agent.isEmpty ? nil : bots.first { $0.agent == agent || $0.id == agent } }

    func date(of bot: Bot) -> Date { max(bot.lastActive ?? .distantPast, summary(bot.chatID)?.date ?? .distantPast) }

    func isUnread(_ row: ChatSummary) -> Bool { row.id != openChat && row.unread.map { $0 > store.seen(row.id) } == true }
    private func markSeen() { if let row = summary(openChat), let date = row.unread { store.setSeen(date, row.id) } }

    func chat(_ id: String) -> ChatModel {
        // shortcut: chats stay in memory until sign-out, drop the least used ones if memory ever gets tight
        if let model = open[id] { return model }
        let model = ChatModel(id: id, app: self)
        open[id] = model
        return model
    }

    func files(of chat: String) -> FilesModel {
        if let model = files[chat] { return model }
        let model = FilesModel(chat: chat, app: self)
        files[chat] = model
        return model
    }

    // MARK: Life cycle

    /// On start and whenever the app comes to the front.
    func activate() async {
        if !isReady {
            // A locked Keychain is not "signed out": stay as it is and try again next time.
            do { account = try await gateway.restore() } catch { return }
            base = await gateway.base
            if account != nil { (chats, bots, panels) = (store.chats, store.bots, store.panels) }
            isReady = true
        }
        themes.wait()
        if account != nil { if live == nil { connectLive() } else { await refreshTheme() } }
    }

    func deactivate() {
        store.saveNow()
        live?.cancel()
        live = nil
        offline?.cancel()
        offline = nil
        // Lets a renewal that is on its way finish; losing its answer could cost the sign-in.
        var task = UIBackgroundTaskIdentifier.invalid
        let end = { @MainActor in
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { end() } }
        Task {
            try? await Task.sleep(for: .seconds(10))
            if task != .invalid { end() }
        }
    }

    /// After a successful sign-in, the first one or a later one.
    func didSignIn() async {
        let host = account?.host
        account = await gateway.account
        base = await gateway.base
        if let new = account?.host {
            if host != nil, host != new { forgetContent() }
            store.use(host: new)
        }
        signIn = nil
        trouble = nil
        connectLive()
    }

    func didPassDomain(_ pass: FrontDoorPass) async {
        await gateway.renewFrontDoor(pass)
        await didSignIn()
    }

    /// Ends this device's sign-in. Throws, and keeps it, when the Mac cannot confirm.
    func signOut() async throws {
        try await gateway.signOut()
        didSignOut()
    }

    func forget() async {
        try? await gateway.forget()
        didSignOut()
    }

    private func didSignOut() {
        openedFile = nil
        live?.cancel()
        live = nil
        offline?.cancel()
        forgetContent()
        store.clear()
        themes.forgetMac()
        (account, trouble, version, macName, found) = (nil, nil, nil, nil, [])
        (isConnected, outdated) = (false, [])
    }

    private func forgetContent() {
        (open, files) = ([:], [:])
        (chats, bots, questions, panels) = ([], [], [], [:])
        (showsPanel, shownWorker, shownFile) = (false, nil, nil)
        (list, place, showsDrawer, hasLoaded, listFailed) = (.sessions, .new, true, false, false)
    }

    // MARK: Live

    func connectLive() {
        live?.cancel()
        isConnected = false
        live = Task { [weak self, gateway] in
            for await signal in gateway.live() {
                guard let self, !Task.isCancelled else { return }
                handle(signal)
            }
            if !Task.isCancelled { self?.live = nil }
        }
    }

    private func networkChanged(to path: String?) {
        defer { lastPath = path }
        guard path != nil, path != lastPath, lastPath != nil || !isConnected, live != nil else { return }
        connectLive()
    }

    private func handle(_ signal: LiveSignal) {
        switch signal {
        case .connected:
            isConnected = true
            offline?.cancel()
            offline = nil
            trouble = nil
            Task { await refresh() }
            for chat in open.values { chat.reload() }
        case .lost(let error):
            isConnected = false
            note(error)
        case .event(.chats(let rows, let isPartial)):
            chatsRevision += 1
            if isPartial {
                for row in rows {
                    if let index = chats.firstIndex(where: { $0.id == row.id }) { chats[index] = row } else { chats.append(row) }
                }
            } else {
                chats = rows
            }
            listChanged(rows)
        case .event(.chat(let id, let event)): open[id]?.apply(event)
        case .event(.question(let card)):
            questions.removeAll { $0.id == card.id }
            questions.append(card)
        case .event(.questionResolved(let id)): close(question: id)
        case .event(.unknown): break
        }
    }

    private func listChanged(_ rows: [ChatSummary]) {
        for row in rows { open[row.id]?.apply(row) }
        markSeen()
        store.keep(chats: chats, bots: bots)
    }

    func close(question id: String) {
        guard let card = questions.first(where: { $0.id == id }) else { return }
        questions.removeAll { $0.id == id }
        open[card.chatID]?.questionClosed(card)
    }

    // MARK: Reading

    func refresh() async {
        async let first: Void = refreshChats()
        async let second: Void = refreshBots()
        async let third: Void = refreshQuestions()
        async let fourth: Void = refreshVersion()
        async let fifth: Void = refreshTheme()
        _ = await (first, second, third, fourth, fifth)
    }

    private func refreshChats() async {
        let revision = chatsRevision
        do {
            let rows = try await gateway.chats()
            outdated.remove("chats")
            (hasLoaded, listFailed) = (true, false)
            // A live update that came in meanwhile is younger.
            guard revision == chatsRevision else { return }
            chats = rows
            listChanged(rows)
        } catch {
            listFailed = true
            note(error)
        }
    }

    private func refreshBots() async {
        do {
            bots = try await gateway.bots()
            outdated.remove("bots")
            store.keep(chats: chats, bots: bots)
        } catch { note(error) }
    }

    private func refreshQuestions() async {
        do { questions = try await gateway.questions() } catch { note(error) }
    }

    private func refreshVersion() async {
        do { version = try await gateway.version() } catch { note(error) }
        if macName == nil { macName = try? await gateway.macName() }
    }

    /// Titles are searched on this device at once; the words inside chats only the Mac knows.
    func search(_ text: String) async {
        found = []
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2, canAct else { return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, let keys = try? await gateway.search(text), !Task.isCancelled else { return }
        found = keys
    }
    func isFound(_ chat: String) -> Bool { found.contains { $0 == chat || $0.hasSuffix(":" + chat) || $0.hasSuffix("_" + chat) } }

    /// Nothing depends on it: without an answer the last theme stays.
    private func refreshTheme() async {
        guard let look = try? await gateway.look() else { return }
        themes.macSaid(look, own: try? await gateway.ownThemes())
    }

    /// Turns any failed call into the state the whole app shows.
    func note(_ error: any Error) {
        switch error as? CrewError {
        case .frontDoor: (trouble, isConnected) = (.domain, false)
        case .signedOut: (trouble, isConnected) = (.kiroCrew, false)
        case .incompatible(let part): outdated.insert(part)
        case .unreachable:
            guard trouble == nil, offline == nil else { return }
            offline = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, !Task.isCancelled else { return }
                offline = nil
                if !isConnected, trouble == nil { trouble = .offline }
            }
        default: break
        }
    }

    func understood(_ part: String) { if outdated.contains(part) { outdated.remove(part) } }

    /// The Mac's Kiro Crew is older than this app can talk to.
    var serverIsTooOld: Bool {
        guard let version, case .tooOld = Compatibility.of(version) else { return false }
        return true
    }

    // MARK: New chats

    /// Creates a chat and hands it the first message. Throws only when there is no chat yet.
    func startSession(_ text: String, files: [PendingFile]) async throws {
        let row = try await gateway.createChat()
        if summary(row.id) == nil { chats.insert(row, at: 0) }
        let model = chat(row.id)
        model.draft = text
        model.take(files)
        show(.session(row.id))
        model.sendWhenReady()
    }

    func threadID(of bot: Bot) async throws -> String {
        if let id = bot.chatID { return id }
        let id = try await gateway.chat(withBot: bot.id)
        if let index = bots.firstIndex(where: { $0.id == bot.id }) { bots[index].chatID = id }
        return id
    }
}
