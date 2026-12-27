#if DEBUG
import CrewKit
import UIKit

/// What UI tests hand over at launch. Not part of a release build.
@MainActor
enum TestSupport {
    private static let environment = ProcessInfo.processInfo.environment
    /// Links the "camera" reads, one per scan, separated by spaces.
    private static var codes = (environment["MYCREW_CODES"] ?? "").split(separator: " ").map(String.init)

    static func nextCode() -> String? { codes.isEmpty ? nil : codes.removeFirst() }

    static func prepare() {
        if environment["MYCREW_STILL"] == "1" { UIView.setAnimationsEnabled(false) }
        guard environment["MYCREW_RESET"] == "1" else { return }
        try? KeychainVault().clear()
        Store().clear()
        if let domain = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: domain) }
    }
}
#endif
