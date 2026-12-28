import CrewKit
import SwiftUI

/// The files of one chat: what was edited, what changed in them, and the folders somebody opened.
@MainActor
final class FilesModel: ObservableObject {
    enum Change: Equatable { case loading, lines(FileChange), hidden }
    /// A line of the open folders, one below the other.
    struct Row: Identifiable {
        enum Kind: Equatable { case folder(isOpen: Bool), file, loading, failed }
        /// The way from the project.
        let id: String
        let name: String
        let level: Int
        let kind: Kind
    }

    private let chat: String
    private unowned let app: AppModel

    @Published private(set) var edited: [EditedFile]?
    @Published private(set) var editedFailed = false
    @Published private(set) var changes: [EditedFile: Change] = [:]
    @Published var browses = false
    /// The file whose changes stand open. At the start it is the newest.
    @Published private(set) var openChange: String?
    private var hasChosen = false
    @Published private(set) var folders: [String: ProjectFolder] = [:]
    @Published private(set) var failedFolders: Set<String> = []
    @Published private var openFolders: Set<String> = []
    private var project: String?

    init(chat: String, app: AppModel) { (self.chat, self.app) = (chat, app) }

    // MARK: Edited

    /// Again every five seconds, for as long as somebody looks.
    func watch() async {
        while !Task.isCancelled {
            if app.canAct { await readEdited() }
            try? await Task.sleep(for: .seconds(5))
        }
    }

    func readEdited() async {
        do {
            let files = try await app.gateway.editedFiles(of: chat)
            if files != edited { edited = files }
            editedFailed = false
            if !hasChosen, openChange != files.first?.path { openChange = files.first?.path }
        } catch is CancellationError {} catch {
            app.note(error)
            editedFailed = true
        }
    }

    // MARK: Changes

    func toggle(_ file: EditedFile) {
        hasChosen = true
        openChange = openChange == file.path ? nil : file.path
    }

    /// A file edited again has another date, so its lines are read again.
    func read(_ file: EditedFile) async {
        guard changes[file] == nil else { return }
        // The older lines stay until the new ones are there.
        changes[file] = changes.first { $0.key.path == file.path }?.value ?? .loading
        do {
            let change = try await app.gateway.change(of: file.path, in: chat)
            changes = changes.filter { $0.key.path != file.path }
            changes[file] = change.map(Change.lines) ?? .hidden
        } catch {
            changes[file] = nil
            if !(error is CancellationError) { app.note(error) }
        }
    }

    // MARK: Browse

    func rows(in project: String) -> [Row] { rows(below: "", level: 0) }

    private func rows(below folder: String, level: Int) -> [Row] {
        guard let content = folders[folder] else {
            return [Row(id: folder + "/…", name: "", level: level, kind: failedFolders.contains(folder) ? .failed : .loading)]
        }
        func way(_ name: String) -> String { folder.isEmpty ? name : folder + "/" + name }
        return content.folders.flatMap { name -> [Row] in
            let isOpen = openFolders.contains(way(name))
            return [Row(id: way(name), name: name, level: level, kind: .folder(isOpen: isOpen))] + (isOpen ? rows(below: way(name), level: level + 1) : [])
        } + content.files.map { Row(id: way($0), name: $0, level: level, kind: .file) }
    }

    func toggle(folder: String, of project: String) {
        if openFolders.remove(folder) == nil { openFolders.insert(folder) }
        if openFolders.contains(folder) { Task { await read(folder: folder, of: project) } }
    }

    /// The project itself, and whatever stands open in it.
    func browse(_ project: String) async {
        if self.project != project { (self.project, folders, openFolders, failedFolders) = (project, [:], [], []) }
        await read(folder: "", of: project)
        for folder in openFolders { await read(folder: folder, of: project) }
    }

    private func read(folder: String, of project: String) async {
        do {
            folders[folder] = try await app.gateway.folder(folder, of: project)
            failedFolders.remove(folder)
        } catch is CancellationError {} catch {
            app.note(error)
            failedFolders.insert(folder)
        }
    }
}
