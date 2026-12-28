import CrewKit
import Foundation

/// The lists and drafts kept on this device, so the app opens with content. Gone after signing out.
/// Holds no sign-in; that is in the Keychain only.
@MainActor
final class Store {
    private struct Content: Codable {
        var host = ""
        var chats: [ChatSummary] = []
        var bots: [Bot] = []
        var drafts: [String: String] = [:]
        /// The server does not know what was read; this device keeps it, counting from the first connection.
        var since: Date?
        var seen: [String: Date]?
        var panels: [String: PanelMemory]?
    }

    private var content = Content()
    private var saving: Task<Void, Never>?
    private let folder = URL.applicationSupportDirectory.appending(path: "MyCrew", directoryHint: .isDirectory)
    private var file: URL { folder.appending(path: "cache.json") }
    /// Files from chats, opened for a preview.
    static let previews = URL.temporaryDirectory.appending(path: "previews", directoryHint: .isDirectory)

    init() {
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Content.self, from: data) { content = saved }
        try? FileManager.default.removeItem(at: Self.previews)
    }

    var chats: [ChatSummary] { content.chats }
    var bots: [Bot] { content.bots }

    /// Another Mac's chats never show up under this one.
    func use(host: String) {
        if content.host != host { content = Content(host: host, since: Date()) }
        save()
    }

    func keep(chats: [ChatSummary], bots: [Bot]) {
        (content.chats, content.bots) = (chats, bots)
        save()
    }

    func draft(_ chat: String) -> String { content.drafts[chat] ?? "" }
    func setDraft(_ text: String, for chat: String) {
        content.drafts[chat] = text.isEmpty ? nil : text
        save()
    }

    var panels: [String: PanelMemory] { content.panels ?? [:] }
    func setPanel(_ panel: PanelMemory, for chat: String) {
        content.panels = (content.panels ?? [:]).merging([chat: panel]) { $1 }
        save()
    }

    func seen(_ chat: String) -> Date { content.seen?[chat] ?? content.since ?? .distantPast }
    func setSeen(_ date: Date, _ chat: String) {
        guard date > seen(chat) else { return }
        content.seen = (content.seen ?? [:]).merging([chat: date]) { $1 }
        save()
    }

    func clear() {
        saving?.cancel()
        saving = nil
        content = Content()
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: Self.previews)
    }

    private func save() {
        guard saving == nil else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    func saveNow() {
        saving?.cancel()
        saving = nil
        guard !content.host.isEmpty, let data = try? JSONEncoder().encode(content) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try? folder.setResourceValues(values)
        try? data.write(to: file, options: [.atomic, .completeFileProtection])
    }
}
