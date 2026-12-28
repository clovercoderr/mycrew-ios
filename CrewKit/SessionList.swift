import Foundation

/// Who a chat belongs to, by Kiro Crew's own rule (`crewModeView` in its website): a chat that a conductor or a bot opened
/// is theirs to show, so it stays out of the person's list for as long as they are open themselves.
extension [ChatSummary] {
    /// The person's own sessions. `open` is the chat on screen.
    public func sessions(botChats: Set<String>, open: String? = nil) -> [ChatSummary] {
        let hiding = Set(lazy.filter { $0.isBotChat && $0.listsWorkers != true }.map(\.id))
        let own = filter { row in
            if row.isBotChat || botChats.contains(row.id) { return false }
            // A conversation from Slack, left out on the Mac, comes back when it waits for the person.
            if row.isHidden == true, row.id != open, row.state != .waiting { return false }
            return row.bot.map { !hiding.contains($0) } ?? true
        }
        let listed = Set(own.map(\.id))
        return own.filter { row in row.conductor.map { !listed.contains($0) } ?? true }.map(withWorkers)
    }

    public func workers(of chat: String) -> [ChatSummary] { filter { $0.owner == chat && $0.id != chat } }

    /// What a worker waits for shows on the chat it belongs to, because that is where it is answered.
    public func withWorkers(_ row: ChatSummary) -> ChatSummary {
        var row = row
        let workers = workers(of: row.id)
        row.asking = workers.count { $0.state == .waiting }
        row.helping = workers.count { $0.state == .running }
        for worker in workers {
            row.needsApproval = row.needsApproval || worker.needsApproval
            row.needsAnswer = row.needsAnswer || worker.needsAnswer
            row.needsMac = row.needsMac || worker.needsMac
        }
        return row
    }
}
