import CrewKit
import SwiftUI

/// A photo or file the person added to the next message.
struct PendingFile: Identifiable {
    enum State: Equatable { case waiting, uploading, ready(Attachment), failed }
    let id = UUID()
    let name: String
    let data: Data
    let thumbnail: UIImage?
    var state = State.waiting

    init(name: String, data: Data, thumbnail: UIImage? = nil) { (self.name, self.data, self.thumbnail) = (name, data, thumbnail) }

    /// Photos go out as JPEG of a sensible size: agents cannot read the iPhone's own format.
    init?(photo: Data) {
        guard let image = UIImage(data: photo) else { return nil }
        let scale = min(1, 2048 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        self.init(name: "photo.jpg", data: jpeg, thumbnail: UIImage(data: jpeg)?.preparingThumbnail(of: CGSize(width: 192, height: 192 * size.height / size.width)))
    }
}

/// One chat: its transcript, the draft, and what the person does in it.
@MainActor
final class ChatModel: ObservableObject {
    enum Note: Equatable { case answeredElsewhere, questionClosed, allowed, rejected, stopFailed, startFailed, quoteGone }
    /// How long nothing new has come while the agent works.
    enum Silence { case none, short, long }

    /// Stands for the chat that does not exist yet: it is created with its first message.
    static let new = "new"

    let id: String
    var isNew: Bool { id == Self.new }
    /// The chat this one takes its work from. Then the person only reads here.
    var owner: String? { app.owner(of: id) }
    private unowned let app: AppModel
    private var gateway: Gateway { app.gateway }

    /// What is on screen. Streamed text is added about ten times a second, everything else at once.
    @Published private(set) var timeline = ChatTimeline()
    @Published private(set) var title = ""
    @Published private(set) var isMissing = false
    @Published private(set) var loadFailed = false
    @Published private(set) var isLoadingOlder = false
    /// Goes up when the text field should have the cursor.
    @Published var wantsTyping = 0
    @Published var draft: String { didSet { if draft != oldValue { app.store.setDraft(draft, for: id) } } }
    @Published private(set) var files: [PendingFile] = []
    /// The answer to the open request that is on its way.
    @Published private(set) var deciding: Gateway.Decision?
    @Published private(set) var isAnswering = false
    @Published private(set) var cardFailed = false
    @Published private(set) var note: Note?
    @Published var quote: Quote?
    @Published private(set) var silence = Silence.none
    @Published private(set) var isStarting = false
    /// The chat's workers as the server listed them last; nil when it has not, or has no such list.
    @Published private(set) var crew: Crew?
    private(set) var lastOutput = Date()
    private var listening: Task<Void, Never>?
    /// What was typed into the question card, so it is not lost when the question closes.
    var typedAnswer = ""

    private var current = ChatTimeline()
    private var flush: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private var handled: Set<String> = []
    private var sendsWhenReady = false

    init(id: String, app: AppModel) {
        (self.id, self.app) = (id, app)
        draft = app.store.draft(id)
    }

    // MARK: Transcript

    private func change(batched: Bool = false, _ edit: (inout ChatTimeline) -> Void) {
        edit(&current)
        if !batched {
            publish()
        } else if flush == nil {
            flush = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(100))
                self?.publish()
            }
        }
        read()
    }

    /// Something new came: the ghosts wait a moment before they show again.
    private func heard() {
        lastOutput = Date()
        if silence != .none { silence = .none }
        listening?.cancel()
        listening = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { self?.silence = .short }
            try? await Task.sleep(for: .seconds(44.3))
            if !Task.isCancelled { self?.silence = .long }
        }
    }

    private func publish() {
        flush?.cancel()
        flush = nil
        let before = timeline
        if !before.isRunning && current.isRunning || before.streaming != current.streaming || before.messages != current.messages { heard() }
        timeline = current
        let open = Set(timeline.approvals.map(\.id))
        if before.approvals.contains(where: { !open.contains($0.id) && !handled.contains($0.id) }) { show(.answeredElsewhere) }
        if before.isRunning, !timeline.isRunning, case .message(let reply)? = timeline.items.last, reply.role == .assistant {
            AccessibilityNotification.Announcement(reply.plainText).post()
        }
    }

    func apply(_ event: ChatEvent) {
        if case .chunk = event { change(batched: true) { $0.apply(event) } } else { change { $0.apply(event) } }
    }
    func apply(_ summary: ChatSummary) { change { $0.apply(summary) } }

    /// The live connection tells who works and who asks. What they do and who is finished is only in this list.
    func readCrew() async {
        do { crew = try await gateway.crew(of: id) } catch is CancellationError {} catch { app.note(error) }
    }

    /// After opening the chat, a reconnect or a new sign-in.
    func reload() {
        if !isNew { change { $0.markStale() } }
        startUploads()
    }

    private func read() {
        guard !isNew, current.needsRead, reading == nil, app.trouble != .domain, app.trouble != .kiroCrew else { return }
        reading = Task {
            defer { reading = nil }
            while current.needsRead, !Task.isCancelled {
                let start = current.startRead()
                do {
                    let page = try await gateway.page(of: id)
                    app.understood("chat")
                    app.understood("message")
                    if !page.title.isEmpty { title = page.title }
                    (isMissing, loadFailed) = (false, false)
                    current.apply(page, startedAt: start)
                    publish()
                } catch {
                    current.markStale()
                    app.note(error)
                    if case .refused(status: 404, _, _) = error as? CrewError { isMissing = true }
                    loadFailed = true
                    return
                }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    func loadOlder() async {
        guard let cursor = timeline.olderCursor, !isLoadingOlder else { return }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        do {
            let page = try await gateway.page(of: id, before: cursor)
            // A read may have started the chat afresh meanwhile.
            if current.olderCursor == cursor { change { $0.applyOlder(page) } }
        } catch { app.note(error) }
    }

    // MARK: Sending

    private var readyFiles: [Attachment] { files.compactMap { if case .ready(let file) = $0.state { file } else { nil } } }
    var hasContent: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty || quote != nil }
    var canSend: Bool { hasContent && readyFiles.count == files.count }

    func send() {
        guard canSend, app.canAct else { return }
        if isNew { return start() }
        let message = ChatTimeline.Outgoing(text: draft.trimmingCharacters(in: .whitespacesAndNewlines), attachments: readyFiles, quote: quote)
        (draft, files, quote) = ("", [], nil)
        deliver(message)
    }

    /// Hands text and files to a real chat. If there is none, both stay here.
    private func start() {
        guard !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                try await app.startSession(draft, files: files)
                (draft, files) = ("", [])
            } catch {
                app.note(error)
                show(.startFailed)
            }
        }
    }

    /// One of the answers the agent offered.
    func send(option: String) {
        guard app.canAct else { return }
        deliver(.init(text: option, attachments: []))
    }

    /// The same message under the same id, so the server's copy still replaces it if it did arrive.
    func retry(_ message: ChatTimeline.Outgoing) {
        guard app.canAct else { return }
        current.removeOutgoing(message.id)
        deliver(.init(id: message.id, text: message.text, attachments: message.attachments, quote: message.quote))
    }

    func discard(_ message: ChatTimeline.Outgoing) {
        change { $0.removeOutgoing(message.id) }
        if draft.isEmpty { draft = message.text }
        quote = quote ?? message.quote
    }

    /// After a turn that failed: asks the same again.
    func repeatLast() {
        guard app.canAct, let last = timeline.messages.last(where: { $0.role == .user }) else { return }
        deliver(.init(text: last.text, attachments: last.attachments, quote: last.quote))
    }

    private func deliver(_ message: ChatTimeline.Outgoing) {
        guard owner == nil else { return }
        handled.formUnion(timeline.approvals.map(\.id))
        change { $0.add(message) }
        Task {
            do {
                let sent = try await gateway.send(message, to: id)
                if sent == .queued { change { $0.mark(message.id, .queued) } } else { change { $0.markStale() } }
            } catch {
                change { $0.mark(message.id, error as? CrewError == .unconfirmed ? .unconfirmed : .failed) }
                app.note(error as? CrewError == .unconfirmed ? CrewError.unreachable : error)
            }
        }
    }

    func stop() {
        guard app.canAct else { return }
        handled.formUnion(timeline.approvals.map(\.id))
        change { $0.markStopping() }
        Task {
            do { try await gateway.stop(id) } catch {
                app.note(error)
                show(.stopFailed)
            }
            change { $0.markStale() }
        }
    }

    // MARK: Files

    func take(_ new: [PendingFile]) {
        files += new
        startUploads()
    }

    func remove(_ file: PendingFile) { files.removeAll { $0.id == file.id } }

    func upload(_ file: PendingFile) {
        guard app.canAct else { return }
        set(file.id, .uploading)
        Task {
            do { set(file.id, .ready(try await gateway.upload(file.data, name: file.name))) } catch {
                let error = error as? CrewError
                app.note(error ?? .unreachable)
                // Goes up by itself after signing in again; anything else is for the person to retry.
                set(file.id, error == .frontDoor || error == .signedOut ? .waiting : .failed)
            }
            if sendsWhenReady { sendWhenReady() }
        }
    }

    private func startUploads() { for file in files where file.state == .waiting { upload(file) } }
    private func set(_ file: UUID, _ state: PendingFile.State) {
        if let index = files.firstIndex(where: { $0.id == file }) { files[index].state = state }
    }

    /// The first message of a new chat goes out once its files are up. If one fails, everything stays in the composer.
    func sendWhenReady() {
        sendsWhenReady = !canSend && !files.contains { $0.state == .failed || $0.state == .waiting }
        if !sendsWhenReady { send() }
    }

    // MARK: Cards

    func decide(_ decision: Gateway.Decision, on request: ApprovalRequest) {
        guard deciding == nil, app.canAct else { return }
        (deciding, cardFailed) = (decision, false)
        handled.insert(request.id)
        Task {
            defer { deciding = nil }
            do {
                try await gateway.decide(decision, on: request, in: id)
                show(decision == .allowOnce ? .allowed : .rejected)
                change { $0.apply(.approvalResolved(request.id)) }
            } catch {
                handled.remove(request.id)
                if case .refused(status: 404, _, _) = error as? CrewError {
                    show(.answeredElsewhere)
                    handled.insert(request.id)
                    change { $0.apply(.approvalResolved(request.id)) }
                } else {
                    cardFailed = true
                    app.note(error)
                }
            }
        }
    }

    func answer(_ card: QuestionCard, _ answers: [String]) { finish(card) { [gateway] in try await gateway.answer(card, answers) } }
    func dismiss(_ card: QuestionCard) { finish(card) { [gateway] in try await gateway.dismiss(card) } }

    private func finish(_ card: QuestionCard, _ work: @escaping @Sendable () async throws -> Void) {
        guard !isAnswering, app.canAct else { return }
        (isAnswering, cardFailed) = (true, false)
        handled.insert(card.id)
        Task {
            defer { isAnswering = false }
            do {
                try await work()
                typedAnswer = ""
                app.close(question: card.id)
                change { $0.markStale() }
            } catch {
                handled.remove(card.id)
                if case .refused(status: 404, _, _) = error as? CrewError { app.close(question: card.id) } else {
                    cardFailed = true
                    app.note(error)
                }
            }
        }
    }

    func questionClosed(_ card: QuestionCard) {
        guard !handled.contains(card.id) else { return }
        show(.questionClosed)
        if draft.isEmpty { draft = typedAnswer }
        typedAnswer = ""
    }

    func show(_ new: Note) {
        note = new
        Task {
            try? await Task.sleep(for: .seconds(5))
            if note == new { note = nil }
        }
    }
}
