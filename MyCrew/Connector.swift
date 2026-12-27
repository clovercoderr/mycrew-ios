import CrewKit
import SwiftUI

/// From a code to a signed-in device. The same steps for every address: the server's answer decides
/// whether the domain wants its own sign-in first.
@MainActor
final class Connector: ObservableObject {
    enum Step: Equatable {
        case start, working, domain, codeExpired, almostThere, unreachable, notKiroCrew, noAccess, needsUpdate
    }

    @Published private(set) var step = Step.start
    @Published var isScanning = false
    @Published var showsDomainPage = false
    @Published var showsNoLink = false

    private let app: AppModel
    private var link: CrewLink?
    private var pass: FrontDoorPass?
    /// The domain sign-in happened after the last scan, so an expired code is not the person's fault.
    private var passIsNew = false

    init(app: AppModel) { self.app = app }

    /// Only the host is ever shown; the link itself signs in whoever has it.
    var host: String { link?.host ?? "" }
    var base: URL? { link?.base }

    /// False when the text is not a link from Kiro Crew.
    func use(_ text: String) -> Bool {
        guard let new = try? CrewLink(text) else { return false }
        link = new
        passIsNew = false
        isScanning = false
        Task { await proceed() }
        return true
    }

    func paste(_ texts: [String]) {
        if !texts.contains(where: use) { showsNoLink = true }
    }

    func proceed() async {
        guard let link else { step = .start; return }
        step = .working
        // A domain sign-in that is still good is used again, but only for its own host.
        if pass == nil, await app.gateway.base == link.base { pass = await app.gateway.pass }
        do {
            try await app.gateway.check(link.base, pass: pass)
            try await app.gateway.connect(link, pass: pass)
            self.link = nil
            step = .start
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            await app.didSignIn()
        } catch {
            switch error as? CrewError {
            case .frontDoor: (pass, step) = (nil, .domain)
            case .linkExpired: step = passIsNew ? .almostThere : .codeExpired
            case .notKiroCrew: step = .notKiroCrew
            case .incompatible: step = .needsUpdate
            default: step = .unreachable
            }
        }
    }

    func domainAnswered(_ result: DomainPage.Result) {
        showsDomainPage = false
        switch result {
        case .passed(let new):
            (pass, passIsNew) = (new, true)
            Task { await proceed() }
        case .refused: step = .noAccess
        case .cancelled: break
        }
    }

    func cancel() { (link, step) = (nil, .start) }
}
