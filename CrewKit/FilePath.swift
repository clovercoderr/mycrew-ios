import Foundation

/// A file on the Mac that a message names, perhaps with a line: `/Users/x/a.swift:12`.
/// What looks like a path is only a guess. The Mac says whether it is one, when somebody taps it.
public struct FilePath: Sendable, Hashable, Identifiable {
    public var id: String { written }
    /// As it stands in the message.
    public let written: String
    public let path: String
    public let line: Int?
    /// `:12` as written.
    private var suffix: String { written.lastIndex(of: "/").flatMap { written[$0...].firstIndex(of: ":") }.map { String(written[$0...]) } ?? "" }

    /// For a file the app already knows, such as an attachment.
    public init(path: String) { (written, self.path, line) = (path, path, nil) }

    /// nil when the text cannot be a path: a command, an address, a branch name, a date.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        var path = text, line: Int?
        if let match = text.firstMatch(of: /:(\d{1,7})(?:-\d{1,7}|:\d{1,7})?$/), let number = Int(match.output.1), number > 0 {
            (path, line) = (String(text[..<match.range.lowerBound]), number)
        }
        guard Self.isPath(path) else { return nil }
        (written, self.path, self.line) = (text, path, line)
    }

    private init(written: String, path: String, line: Int?) { (self.written, self.path, self.line) = (written, path, line) }

    /// The same rules as `isPathCandidate` in Kiro Crew's page, for a Mac.
    static func isPath(_ text: String) -> Bool {
        guard text.contains("/"), !text.hasPrefix("//"), !text.hasPrefix("/api/"),
              !text.contains(where: { "$`&;|<>\"?*:\\\n".contains($0) }),
              // A command with a path behind it, not one path.
              text.firstMatch(of: /\s(?:--?[A-Za-z][A-Za-z0-9-]*(?=\s|$)|~?\/|\.{1,2}\/)/) == nil else { return false }
        let hasEnding = text.firstMatch(of: /\.(?=[A-Za-z0-9]*[A-Za-z])[A-Za-z0-9]{1,8}$/) != nil
        if text.hasPrefix("~/") || text.hasPrefix("./") || text.hasPrefix("../") { return true }
        // `/goal` is a command for the agent.
        if text.hasPrefix("/") { return hasEnding || text.split(separator: "/").count > 1 }
        return hasEnding
    }

    /// The name with its real ending, for saving and showing.
    public var name: String {
        // The upload route puts 32 hex digits and "_" before the name.
        (path as NSString).lastPathComponent.replacing(/^[0-9a-f]{32}_/, with: "")
    }
    public var folder: String { (path as NSString).deletingLastPathComponent }
    var ending: String { (path as NSString).pathExtension.lowercased() }

    /// A relative path belongs to a folder: the chat's project, or the file it stands in.
    public func resolved(in folder: String?) -> FilePath {
        guard let folder, folder.hasPrefix("/"), !path.hasPrefix("/"), !path.hasPrefix("~") else { return self }
        let whole = path.hasPrefix("./") ? String(path.dropFirst(2)) : path
        return FilePath(written: written, path: (folder == "/" ? "" : folder) + "/" + whole, line: line)
    }

    /// The other reading of `report:12`: a file with that name.
    public var literal: FilePath? { line == nil ? nil : FilePath(written: written, path: path + suffix, line: nil) }

    public enum Kind: Sendable { case picture, document, markdown, text, other }

    public var kind: Kind {
        switch ending {
        case "png", "jpg", "jpeg", "gif", "webp", "bmp": .picture
        case "pdf": .document
        case "md", "markdown": .markdown
        case "zip", "gz", "tgz", "tar", "7z", "dmg", "pkg", "ipa", "docx", "doc", "xlsx", "xls", "pptx", "ppt", "pages", "numbers", "key",
             "mp3", "m4a", "wav", "aiff", "mp4", "mov", "m4v", "heic", "tiff", "tif", "ico", "ttf", "otf", "usdz", "epub", "sqlite", "db": .other
        default: .text
        }
    }
}
