import Foundation

public enum LiveEvent: Sendable {
    /// Every open chat, or with `isPartial` only some of them.
    case chats([ChatSummary], isPartial: Bool)
    /// Something inside one chat; `ChatTimeline` understands it.
    case chat(id: String, ChatEvent)
    case question(QuestionCard)
    case questionResolved(id: String)
    /// An event this version of the app does not know, or cannot read. Ignored.
    case unknown(String)

    init(_ json: JSON) {
        let name = json["type"].text ?? ""
        self = Self.parse(name, json["data"], json) ?? .unknown(name)
    }

    private static func parse(_ name: String, _ data: JSON, _ frame: JSON) -> LiveEvent? {
        guard let event = Contract.Event(rawValue: name) else { return nil }
        switch event {
        case .slots:
            return data.array.map { .chats($0.compactMap(ChatSummary.init), isPartial: frame["slotsPartial"].flag) }
        case .questionCard: return QuestionCard(data).map(LiveEvent.question)
        case .questionResolved: return (data[Contract.Card.askID].text ?? data[Contract.Card.cardID].text).map(LiveEvent.questionResolved)
        default: break
        }
        guard let chat = data["slot"].text else { return nil }
        typealias Row = Contract.Message
        typealias Tool = Contract.Tool
        let inner: ChatEvent? = switch event {
        case .chatMessage: ChatMessage(data).map(ChatEvent.message)
        case .chatChunk: .chunk(text: data[Row.content].string ?? "", seq: data[Row.seq].int, gen: data[Row.gen].string)
        case .chatSegment: .segment
        case .chatStatus: .status
        case .chatDone: .done
        case .toolCall: data[Tool.callID].text.map {
            .step(callID: $0, title: data["tool"].text, purpose: data[Tool.purpose].text, input: data["input_preview"].text)
        }
        case .toolResult: data[Tool.callID].text.map { .stepOutput(callID: $0, output: data[Tool.output].text ?? "") }
        case .approvalResolved: data["id"].text.map(ChatEvent.approvalResolved)
        default: .changed
        }
        return inner.map { .chat(id: chat, $0) }
    }
}

public enum ChatEvent: Sendable {
    case message(ChatMessage)
    case chunk(text: String, seq: Int?, gen: String?)
    /// The text streamed so far is a finished piece.
    case segment
    /// The agent is at work.
    case status
    case step(callID: String, title: String?, purpose: String?, input: String?)
    case stepOutput(callID: String, output: String)
    case approvalResolved(String)
    case done
    /// Changed in a way that is simplest to read again.
    case changed
}
