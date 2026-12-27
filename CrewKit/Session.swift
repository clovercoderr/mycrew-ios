import Foundation
import Security

/// The front door's cookies for exactly one host, from its own sign-in page.
/// A later OAuth sign-in in the system sheet would add its token here and in `Gateway.request`, nowhere else.
public struct FrontDoorPass: Codable, Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let host: String
    let cookies: [String: String]

    /// Takes only cookies that belong to `base`'s own host, and never Kiro Crew's.
    public init?(cookies: [HTTPCookie], for base: URL) {
        guard let host = base.host?.lowercased() else { return nil }
        let own = cookies.filter { cookie in
            let domain = cookie.domain.lowercased()
            return (domain == host || domain == "." + host) && !cookie.value.isEmpty
                && !cookie.name.hasPrefix(Contract.accessCookiePrefix) && !cookie.name.hasPrefix(Contract.refreshCookiePrefix)
        }
        guard !own.isEmpty else { return nil }
        self.host = host
        self.cookies = Dictionary(own.map { ($0.name, $0.value) }, uniquingKeysWith: { _, last in last })
    }

    public var description: String { "FrontDoorPass(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

/// This device's own sign-in: an access and a refresh cookie, always renewed together, plus the front door's pass if there is one.
public struct DeviceSession: Codable, Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let base: URL
    var accessName: String
    var access: String
    var refreshName: String
    var refresh: String
    var accessExpires: Date
    var pass: FrontDoorPass?

    init(base: URL, cookies: (access: HTTPCookie, refresh: HTTPCookie), pass: FrontDoorPass?) {
        self.base = base
        self.pass = pass
        (accessName, access, refreshName, refresh) = (cookies.access.name, cookies.access.value, cookies.refresh.name, cookies.refresh.value)
        accessExpires = cookies.access.expiresDate ?? Date().addingTimeInterval(3600)
    }

    /// Cookies from a sign-in or renewal answer, or nil when the server issued none.
    static func cookies(in response: HTTPURLResponse, for url: URL) -> (access: HTTPCookie, refresh: HTTPCookie)? {
        var fields: [String: String] = [:]
        for (key, value) in response.allHeaderFields { if let key = key as? String, let value = value as? String { fields[key] = value } }
        let live = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
            .filter { !$0.value.isEmpty && ($0.expiresDate.map { $0 > Date() } ?? true) }
        guard let access = live.first(where: { $0.name.hasPrefix(Contract.accessCookiePrefix) }),
              let refresh = live.first(where: { $0.name.hasPrefix(Contract.refreshCookiePrefix) }) else { return nil }
        return (access, refresh)
    }

    public var description: String { "DeviceSession(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}

public protocol SessionVault: Sendable {
    func load() throws -> DeviceSession?
    func save(_ session: DeviceSession) throws
    func clear() throws
}

/// Keychain, this device only: never in a backup or on another device.
public struct KeychainVault: SessionVault {
    public struct Failure: Error { public let status: OSStatus }
    let service: String

    /// Named after the app's bundle id, so an update keeps the sign-in as long as that id stays.
    public init(service: String = (Bundle.main.bundleIdentifier ?? "mycrew") + ".session") { self.service = service }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "device"]
    }

    public func load() throws -> DeviceSession? {
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Failure(status: status) }
        return try? JSONDecoder().decode(DeviceSession.self, from: data)
    }

    public func save(_ session: DeviceSession) throws {
        let values: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(session),
                                     kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    public func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}
