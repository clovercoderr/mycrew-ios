import Foundation

/// A file the agent created or changed in one chat.
public struct EditedFile: Identifiable, Sendable, Hashable {
    public var id: String { path }
    public let path: String
    public let date: Date?
    /// False once it is gone from the Mac.
    public let exists: Bool

    init?(_ json: JSON) {
        typealias Field = Contract.EditedFile
        guard let path = json[Field.path].text else { return nil }
        (self.path, date, exists) = (path, json[Field.date].date, json[Field.exists].flag)
    }
}

/// What is in one folder of a project: names only.
public struct ProjectFolder: Sendable, Equatable {
    public let folders: [String], files: [String]

    /// The server names everything by its way from the project; `folder` is that way, "" for the project itself.
    init(_ json: JSON, folder: String) throws {
        typealias Field = Contract.ProjectTree
        guard let paths = json[Field.paths].array, let directories = json[Field.directories].array else { throw CrewError.incompatible("project files") }
        func names(_ list: [JSON]) -> [String] {
            let start = folder.isEmpty ? "" : folder + "/"
            return list.compactMap(\.text).filter { $0.hasPrefix(start) }.map { String($0.dropFirst(start.count)) }
                .filter { !$0.isEmpty && !$0.contains("/") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        (folders, files) = (names(directories), names(paths))
    }
}

extension Gateway {
    /// Newest first.
    public func editedFiles(of chat: String) async throws -> [EditedFile] {
        guard let rows = try await call(.editedFiles, query: [Contract.EditedFile.slot.rawValue: chat])[Contract.EditedFile.files].array else {
            throw CrewError.incompatible("edited files")
        }
        return rows.compactMap(EditedFile.init)
    }

    /// What the chat last changed in a file; nil when the Mac can't show it.
    public func change(of path: String, in chat: String) async throws -> FileChange? {
        typealias Field = Contract.EditedFile
        do {
            let json = try await call(.fileChange, query: [Field.slot.rawValue: chat, Field.path.rawValue: path])
            guard json[Field.available].flag, let change = FileChange(json), !change.lines.isEmpty else { return nil }
            return change
        } catch CrewError.refused(let status, _, _) where [403, 404].contains(status) { return nil }
    }

    /// One folder of a chat's project. The server reads only folders of projects it knows.
    public func folder(_ folder: String, of project: String) async throws -> ProjectFolder {
        typealias Field = Contract.ProjectTree
        var query = [Field.shallow.rawValue: "1", Field.path.rawValue: project]
        if !folder.isEmpty { query[Field.folder.rawValue] = folder }
        return try ProjectFolder(await call(.projectTree, query: query), folder: folder)
    }
}
