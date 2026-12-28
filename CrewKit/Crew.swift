import Foundation

/// Somebody a conductor or a bot gave work to.
public struct CrewWorker: Identifiable, Sendable, Equatable {
    /// In the order the person reads them: first who needs them, then what moves.
    public enum State: Int, Sendable, CaseIterable { case approval, working, withConductor, interrupted, waiting, done }

    /// Also the id of its chat, unless it works on another computer.
    public let id: String
    public var title: String
    public var agent: String
    public var state: State
    /// What it is doing, in one line.
    public var summary: String
    public var date: Date?
    /// The name of the other computer it works on. Its chat can't be opened from here.
    public var computer: String?

    init?(_ json: JSON) {
        typealias Field = Contract.Crew
        guard let key = json[Field.key].text else { return nil }
        id = key
        title = json[Field.title].text ?? ""
        agent = json[Field.agent].text ?? ""
        summary = json[Field.summary].text ?? ""
        date = json[Field.lastActivity].date ?? json[Field.created].date
        computer = json[Field.computer].text
        state = switch json[Field.group].text.flatMap(Contract.CrewGroup.init) {
        case .approval: .approval
        case .working: .working
        case .withConductor: .withConductor
        case .interrupted: .interrupted
        case .done: .done
        case .waiting, nil: .waiting
        }
    }

    /// As far as the list of chats knows. It can't tell that a worker is finished.
    init(_ chat: ChatSummary) {
        (id, title, agent, summary, date) = (chat.id, chat.title, chat.agent, chat.lastMessage, chat.date)
        // A worker's question goes to its conductor, not to the person.
        state = chat.needsApproval ? .approval : chat.needsAnswer ? .withConductor : chat.isRunning ? .working : chat.isInterrupted == true ? .interrupted : .waiting
    }
}

public struct Crew: Sendable, Equatable {
    /// Everybody who is not finished, sorted.
    public private(set) var active: [CrewWorker] = []
    public private(set) var finished = 0

    public init() {}

    init(_ json: JSON) throws {
        typealias Field = Contract.Crew
        guard let rows = json[Field.workers].array else { throw CrewError.incompatible("crew") }
        self.init(rows.compactMap(CrewWorker.init), leftOut: json[Field.leftOut].int ?? 0)
    }

    init(_ workers: [CrewWorker], leftOut: Int = 0) {
        active = workers.filter { $0.state != .done }.sorted {
            ($0.state.rawValue, $1.date ?? .distantPast) < ($1.state.rawValue, $0.date ?? .distantPast)
        }
        finished = workers.count - active.count + leftOut
    }

    /// The list from the server with what the live connection has told since: news comes there first.
    public func with(live: Crew) -> Crew {
        let now = Dictionary(live.active.map { ($0.id, $0) }) { $1 }
        var workers = active.map { worker in
            guard let news = now[worker.id] else { return worker }
            var worker = worker
            // Working, asking and approvals are certain; "waiting" may have a better word from the server.
            if news.state.rawValue <= CrewWorker.State.working.rawValue { worker.state = news.state } else if worker.state.rawValue <= CrewWorker.State.working.rawValue { worker.state = news.state }
            if !news.title.isEmpty { worker.title = news.title }
            return worker
        }
        let known = Set(active.map(\.id))
        // Somebody new, not a finished one: those have no chat that works or asks.
        workers += live.active.filter { !known.contains($0.id) && $0.state.rawValue <= CrewWorker.State.working.rawValue }
        var crew = Crew(workers)
        crew.finished = finished
        return crew
    }
}

extension [ChatSummary] {
    /// The workers of a chat as far as this list knows them.
    public func crew(of chat: String) -> Crew { Crew(workers(of: chat).map(CrewWorker.init)) }
}
