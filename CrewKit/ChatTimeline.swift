import Foundation

/// One chat as shown on screen, built from transcript reads and live events in any order.
///
/// The transcript is the truth. Live events only fill the time until the next read, so a lost, late or
/// repeated event can neither lose nor double a message for good.
public struct ChatTimeline: Sendable {
    public struct Outgoing: Identifiable, Sendable, Equatable {
        public enum State: Sendable, Equatable { case sending, queued, unconfirmed, failed }
        public let id: String
        public let text: String
        public let attachments: [Attachment]
        public let quote: Quote?
        public internal(set) var state = State.sending
        var revision = 0

        public init(id: String = UUID().uuidString.lowercased(), text: String, attachments: [Attachment], quote: Quote? = nil) {
            (self.id, self.text, self.attachments, self.quote) = (id, text, attachments, quote)
        }
    }

    public enum Item: Identifiable, Sendable, Equatable {
        case message(ChatMessage)
        case steps([ChatMessage])

        public var id: String {
            switch self {
            case .message(let message): message.id
            case .steps(let steps): "steps-\(steps[0].id)"
            }
        }
    }

    private struct Chunk: Sendable { let text: String, seq: Int?, gen: String?, revision: Int }

    public private(set) var messages: [ChatMessage] = []
    public private(set) var outgoing: [Outgoing] = []
    public private(set) var isLoaded = false
    public private(set) var isRunning = false
    public private(set) var isStopping = false
    public private(set) var hasOlder = false
    public private(set) var olderCursor: Int?
    /// Set when only another read can tell the truth.
    public private(set) var needsRead = true
    /// Counts every change, so a read knows which changes are younger than itself.
    public private(set) var revision = 0

    private var streamBase = ""
    private var chunks: [Chunk] = []
    private var lastPiece: (seq: Int, gen: String?)?

    public init() {}

    /// The reply being written, or "".
    public var streaming: String { streamBase + chunks.map(\.text).joined() }
    public var approvals: [ApprovalRequest] { messages.compactMap(\.approval).filter { !$0.isResolved } }

    /// What to draw: tool steps in a row fold into one item; bookkeeping rows are left out.
    public var items: [Item] {
        var items: [Item] = []
        let refused = Set(messages.filter { $0.outcome == .refused }.compactMap(\.toolCallID))
        let shown = Set(messages.map(\.id))
        for var message in messages {
            switch message.role {
            case .tool:
                // "Approved" and "Refused" rows repeat a step that is already there.
                if message.outcome == .approved { continue }
                if let call = message.toolCallID, refused.contains(call) {
                    if message.outcome == .refused, shown.contains(ChatMessage.stepID(call)) { continue }
                    message.outcome = .refused
                }
                if case .steps(let steps) = items.last { items[items.count - 1] = .steps(steps + [message]) } else { items.append(.steps([message])) }
            case .approval, .other: continue
            case .user, .assistant, .error, .notice:
                if !message.text.trimmed.isEmpty || !message.attachments.isEmpty || message.quote != nil || !message.changes.isEmpty { items.append(.message(message)) }
            }
        }
        return items
    }

    // MARK: Reads

    /// Call right before a read starts, and hand the result to `apply(_:startedAt:)`.
    public mutating func startRead() -> Int {
        needsRead = false
        return revision
    }

    /// The live connection was lost, or a read failed.
    public mutating func markStale() { needsRead = true }

    /// The newest page.
    public mutating func apply(_ page: ChatPage, startedAt: Int) {
        let known = Set(page.messages.map(\.id))
        let texts = Set(page.messages.filter { $0.role == .assistant }.map(\.text.trimmed))
        // Older pages already loaded stay, as long as they join up with this one.
        var older: [ChatMessage] = []
        if let first = page.messages.first, let join = messages.firstIndex(where: { $0.id == first.id }) {
            older = messages[..<join].filter { !$0.isProvisional && !known.contains($0.id) }
        }
        let olderIDs = Set(older.map(\.id))
        let younger = messages.filter {
            $0.revision > startedAt && !known.contains($0.id) && !olderIDs.contains($0.id)
                && !($0.isProvisional && texts.contains($0.text.trimmed))
        }
        if older.isEmpty { (hasOlder, olderCursor) = (page.hasMore, page.nextBefore) }
        messages = older + page.messages + younger

        if let stream = page.streaming {
            streamBase = stream.text
            // Pieces numbered at or below the read's own number are already in its text.
            chunks = chunks.filter { chunk in
                guard let seq = chunk.seq, let last = stream.seq, chunk.gen == stream.gen else { return chunk.revision > startedAt }
                return seq > last
            }
            if let seq = stream.seq, lastPiece.map({ $0.gen != stream.gen || $0.seq < seq }) ?? true { lastPiece = (seq, stream.gen) }
        } else {
            streamBase = ""
            chunks = chunks.filter { $0.revision > startedAt }
        }
        if revision == startedAt { (isRunning, isStopping) = (page.isRunning, page.isStopping) }

        outgoing = outgoing.compactMap { item in
            var item = item
            if messages.contains(where: { $0.sendID == item.id }) { return nil }
            if page.queuedSendIDs.contains(item.id) {
                item.state = .queued
            } else if item.revision <= startedAt, item.state == .unconfirmed || item.state == .queued {
                // This read is younger than the attempt and does not have it.
                item.state = .failed
            }
            return item
        }
        isLoaded = true
    }

    public mutating func applyOlder(_ page: ChatPage) {
        let known = Set(messages.map(\.id))
        messages = page.messages.filter { !known.contains($0.id) } + messages
        (hasOlder, olderCursor) = (page.hasMore, page.nextBefore)
    }

    // MARK: Live events

    public mutating func apply(_ event: ChatEvent) {
        revision += 1
        switch event {
        case .message(var message):
            message.revision = revision
            if message.role == .assistant { settle(message) }
            if message.role == .user { outgoing.removeAll { $0.id == message.sendID } }
            upsert(message)
        case .chunk(let text, let seq, let gen):
            if let seq {
                if let last = lastPiece, last.gen == gen {
                    if seq <= last.seq { return }
                    if seq > last.seq + 1 { needsRead = true }
                }
                lastPiece = (seq, gen)
            }
            isRunning = true
            chunks.append(Chunk(text: text, seq: seq, gen: gen, revision: revision))
        case .segment: finishStream()
        case .status: isRunning = true
        case .step(let callID, let title, let purpose, let input):
            finishStream()
            isRunning = true
            let id = ChatMessage.stepID(callID)
            var step = messages.first { $0.id == id } ?? ChatMessage(id: id, role: .tool, text: "")
            step.date = step.date ?? Date()
            step.toolCallID = callID
            step.revision = revision
            if let title { step.text = ChatMessage.splitLead(title).1 }
            step.purpose = purpose ?? step.purpose
            step.input = input.map(ChatMessage.readable) ?? step.input
            upsert(step)
        case .stepOutput(let callID, let output):
            guard let index = messages.firstIndex(where: { $0.id == ChatMessage.stepID(callID) }) else { needsRead = true; return }
            messages[index].output = output
            messages[index].revision = revision
        case .approvalResolved(let id):
            for index in messages.indices where messages[index].approval?.requestID == id { messages[index].approval?.isResolved = true }
            needsRead = true
        case .done:
            finishStream()
            (isRunning, isStopping) = (false, false)
            needsRead = true
        case .changed: needsRead = true
        }
    }

    /// The chat's row in the list: a request or a new turn may be waiting to be read.
    public mutating func apply(_ summary: ChatSummary) {
        if summary.needsApproval == approvals.isEmpty || summary.isRunning != isRunning { needsRead = true }
        if summary.isRunning != isRunning { revision += 1 }
        (isRunning, isStopping) = (summary.isRunning, summary.isStopping)
    }

    // MARK: Sending

    public mutating func add(_ message: Outgoing) {
        revision += 1
        var message = message
        message.revision = revision
        outgoing.append(message)
    }

    public mutating func mark(_ id: String, _ state: Outgoing.State) {
        guard let index = outgoing.firstIndex(where: { $0.id == id }) else { return }
        revision += 1
        outgoing[index].state = state
        outgoing[index].revision = revision
        if state == .unconfirmed || state == .queued { needsRead = true }
    }

    public mutating func removeOutgoing(_ id: String) { outgoing.removeAll { $0.id == id } }
    public mutating func markStopping() { isStopping = true }

    // MARK: Helpers

    private mutating func upsert(_ message: ChatMessage) {
        if let index = messages.firstIndex(where: { $0.id == message.id }) { messages[index] = message } else { messages.append(message) }
    }

    private mutating func finishStream() {
        let text = streaming
        (streamBase, chunks) = ("", [])
        // A finished row for this text may have come first.
        guard !text.trimmed.isEmpty, messages.last(where: { $0.role == .assistant })?.text.trimmed != text.trimmed else { return }
        var message = ChatMessage(id: "live-\(revision)", role: .assistant, text: text)
        message.isProvisional = true
        message.date = Date()
        message.revision = revision
        messages.append(message)
    }

    /// The finished row of a reply replaces the text that was streamed for it.
    private mutating func settle(_ message: ChatMessage) {
        let final = message.text.trimmed
        if let index = messages.lastIndex(where: { $0.isProvisional }), final.hasPrefix(messages[index].text.trimmed.prefix(80)) {
            messages[index].id = message.id
        }
        let live = streaming.trimmed
        if !live.isEmpty, final.hasPrefix(live.prefix(80)) { (streamBase, chunks) = ("", []) }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
