import Foundation

/// What the panel on the right can show.
enum PanelTab: String, Codable, CaseIterable, Hashable {
    case crew, files, changes
}

/// How a chat's panel was left. Each chat has its own.
struct PanelMemory: Codable, Equatable {
    /// Only beside the chat. Over the chat the panel always starts closed, so no chat opens covered.
    var isOpen = false
    var tab: PanelTab?
    /// Dragged by the person.
    var width: Double?
}

/// Lengths of the panel, all in the app's own points.
enum PanelSize {
    static let least: CGFloat = 320, most: CGFloat = 460, chat: CGFloat = 480, goodChat: CGFloat = 560
    /// Between chat and panel, and between panel and the edge.
    static let gap: CGFloat = 8
    static let over: CGFloat = 400, uncovered: CGFloat = 56

    /// `row` is the room for chat and panel together.
    static func fits(in row: CGFloat) -> Bool { row >= least + chat + 2 * gap }

    static func width(_ wanted: Double?, in row: CGFloat) -> CGFloat {
        let room = row - 2 * gap
        guard let wanted else { return max(least, min(most, row * 0.4, room - goodChat)) }
        return max(least, min(wanted, room - chat))
    }
}
