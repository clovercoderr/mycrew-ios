import Foundation

/// A sign-in link from the Mac, on whatever https address the Mac has.
/// It signs in whoever holds it, so it never describes itself.
public struct CrewLink: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let base: URL
    let token: String

    public enum Problem: Error, Equatable, Sendable { case notALink, needsHTTPS }

    public var host: String { base.host ?? "" }

    public init(_ text: String) throws(Problem) {
        #if targetEnvironment(simulator)
        try self.init(text, allowLoopback: true)
        #else
        try self.init(text, allowLoopback: false)
        #endif
    }

    init(_ text: String, allowLoopback: Bool) throws(Problem) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count < 8192, let parts = URLComponents(string: text), let host = parts.host?.lowercased(), !host.isEmpty,
              let scheme = parts.scheme?.lowercased(), ["https", "http"].contains(scheme),
              parts.user == nil, parts.password == nil, ["", "/"].contains(parts.path),
              let token = parts.queryItems?.first(where: { $0.name == Contract.linkTokenQuery })?.value, !token.isEmpty
        else { throw .notALink }
        if scheme == "http", !(allowLoopback && ["127.0.0.1", "localhost"].contains(host)) { throw .needsHTTPS }
        var base = URLComponents()
        base.scheme = scheme
        base.host = host
        base.port = parts.port
        guard let url = base.url else { throw .notALink }
        self.base = url
        self.token = token
    }

    public var description: String { "CrewLink(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
