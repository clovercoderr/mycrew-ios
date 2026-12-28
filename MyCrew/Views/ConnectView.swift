import CrewKit
import SwiftUI

/// The first screen, and as a sheet the way back in when only the Kiro Crew sign-in has run out.
struct ConnectView: View {
    @ObservedObject var connector: Connector
    /// Set when shown as a sheet over a connected app.
    var close: (() -> Void)?
    @Environment(\.theme) private var theme
    @ViewState private var showsHelp = false

    var body: some View {
        content
            .zoomFrame(maxWidth: Size.column)
            .zoomFrame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.bg.ignoresSafeArea())
            .overlay(alignment: .topLeading) { if let close { FloatingButton("Close", "x", act: close).zoomPadding(12) } }
            .sheet(isPresented: $showsHelp) { HelpView { showsHelp = false; connector.isScanning = true }.themed(theme) }
            .fullScreenCover(isPresented: $connector.isScanning) { ScannerView(connector: connector).noLinkAlert(connector).themed(theme) }
            .sheet(isPresented: $connector.showsDomainPage) {
                if let base = connector.base { DomainPage(base: base, done: connector.domainAnswered).themed(theme) }
            }
            .noLinkAlert(connector, isActive: !connector.isScanning)
    }

    @ViewBuilder private var content: some View {
        switch connector.step {
        case .start: start
        case .working: ProgressView().controlSize(.large).tint(theme.accent).accessibilityLabel("Connecting")
        case .domain:
            StateScreen(icon: "globe", color: theme.accent, title: "Sign in to your domain",
                        text: "Your domain asks for its own sign-in first. After that, it continues by itself.", host: connector.host) {
                Button("Sign in") { connector.showsDomainPage = true }.buttonStyle(CrewButton(.main, isBig: true))
                Button("Cancel") { connector.cancel() }.buttonStyle(CrewButton(.text, isBig: true))
            }
        case .codeExpired:
            StateScreen(icon: "clock", color: theme.warn, title: "The code has expired",
                        text: "A code lasts only about 5 minutes. Click “Connect your phone” on your Mac again and scan the new code.") {
                scanButton("Scan new code")
                PasteLink(connector: connector)
            }
        case .almostThere:
            StateScreen(icon: "check", color: theme.ok, title: "Almost there",
                        text: "You're signed in to your domain. Only the QR code has expired in the meantime. Show a new one on your Mac and scan it.") {
                scanButton("Scan new code")
                PasteLink(connector: connector)
            }
        case .unreachable:
            StateScreen(icon: "wifi-off", color: theme.danger, title: "Your Mac can't be reached",
                        text: "Check that the Mac is awake and online, and that Tailscale or your own domain is working.", host: connector.host) {
                Button("Try again") { Task { await connector.proceed() } }.buttonStyle(CrewButton(.main, isBig: true))
                scanButton("Scan another code", isMain: false)
            }
        case .notKiroCrew:
            StateScreen(icon: "circle-question-mark", color: theme.warn, title: "Kiro Crew not found",
                        text: "Something else answers at this address. Check the link in Kiro Crew on your Mac.", host: connector.host) {
                scanButton("Scan another code")
            }
        case .noAccess:
            StateScreen(icon: "lock", color: theme.danger, title: "No access",
                        text: "Your domain doesn't allow this account. Sign in with another one.", host: connector.host) {
                Button("Sign in again") { connector.showsDomainPage = true }.buttonStyle(CrewButton(.main, isBig: true))
                Button("Cancel") { connector.cancel() }.buttonStyle(CrewButton(.text, isBig: true))
            }
        case .needsUpdate:
            StateScreen(icon: "circle-alert", color: theme.warn, title: "MyCrew needs an update",
                        text: "Kiro Crew on your Mac has changed in a way this version of MyCrew doesn't understand yet.") {
                Button("Try again") { Task { await connector.proceed() } }.buttonStyle(CrewButton(.main, isBig: true))
            }
        }
    }

    private func scanButton(_ title: LocalizedStringKey, isMain: Bool = true) -> some View {
        Button(title) { connector.isScanning = true }.buttonStyle(CrewButton(isMain ? .main : .text, isBig: true))
    }

    @ViewBuilder private var start: some View {
        if close == nil {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    welcome
                    Spacer(minLength: 24)
                    startButtons
                }
                ScrollView { VStack(spacing: 32) { welcome; startButtons } }
            }
            .zoomPadding(.horizontal, 24)
        } else {
            StateScreen(icon: "key-round", color: theme.accent, title: "Please sign in again",
                        text: "Your sign-in has ended. Your sessions are still there. Scan a new code from your Mac.") {
                scanButton("Scan QR code")
                PasteLink(connector: connector)
            }
        }
    }

    private var welcome: some View {
        VStack(spacing: 0) {
            Image("Logo").resizable().zoomFrame(width: 80, height: 80).clipShape(.rect(cornerRadius: 80 * Radius.appIcon)).accessibilityHidden(true)
            Text(verbatim: "MyCrew").style(.appName).foregroundStyle(theme.textStrong).accessibilityAddTraits(.isHeader).zoomPadding(.top, 20)
            Text(UIDevice.current.userInterfaceIdiom == .pad ? "Connect this iPad to Kiro Crew on your Mac." : "Connect this iPhone to Kiro Crew on your Mac.")
                .style(.body).foregroundStyle(theme.muted).multilineTextAlignment(.center).zoomPadding(.top, 8)
            VStack(alignment: .leading, spacing: 16) {
                NumberedStep(1, "Open Kiro Crew on your Mac and click “Connect your phone”.")
                NumberedStep(2, "Show the QR code and scan it.")
            }
            .zoomFrame(maxWidth: .infinity, alignment: .leading)
            .zoomPadding(.top, 32)
        }
    }

    private var startButtons: some View {
        VStack(spacing: 4) {
            Button { connector.isScanning = true } label: {
                HStack(spacing: 8) { Icon("qr-code", 18); Text("Scan QR code") }
            }
            .buttonStyle(CrewButton(.main, isBig: true))
            .accessibilityLabel("Scan QR code")
            PasteLink(connector: connector)
            Button { showsHelp = true } label: {
                HStack(spacing: 6) { Text("Reach your Mac from anywhere").style(.search); Icon("chevron-right", 14) }.foregroundStyle(theme.muted)
            }
            .buttonStyle(IconButton())
        }
        .zoomPadding(.bottom, 8)
    }
}

/// Apple's own paste button, so iOS does not ask again.
struct PasteLink: View {
    @ObservedObject var connector: Connector
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(spacing: 2) {
            PasteButton(payloadType: String.self) { texts in Task { @MainActor in connector.paste(texts) } }
                .buttonBorderShape(.capsule)
                .tint(Palette.paste)
                .accessibilityLabel("Paste link")
                .accessibilityIdentifier("paste-link")
            Text("Paste the link from Kiro Crew").style(.note).foregroundStyle(theme.muted)
        }
        .zoomFrame(minHeight: Size.bigButton)
        .zoomPadding(.top, 6)
    }
}

private extension View {
    func noLinkAlert(_ connector: Connector, isActive: Bool = true) -> some View {
        alert("No link found", isPresented: Binding { isActive && connector.showsNoLink } set: { connector.showsNoLink = $0 }) {
            Button("OK") {}
        } message: { Text("Copy the link from Kiro Crew first.") }
    }
}

/// One layout for everything that can go wrong or comes in between.
struct StateScreen<Actions: View>: View {
    let icon: String
    let color: Color
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    var host = ""
    @ViewBuilder let actions: Actions
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Icon(icon, 26).foregroundStyle(color).zoomFrame(width: 56, height: 56).background(color.opacity(0.14), in: .rect(cornerRadius: Radius.message))
                Text(title).style(.stateTitle).foregroundStyle(theme.textStrong).accessibilityAddTraits(.isHeader).zoomPadding(.top, 20)
                Text(text).style(.body).foregroundStyle(theme.muted).zoomPadding(.top, 10)
                if !host.isEmpty {
                    HStack(spacing: 6) { Icon("lock", 12); Text(verbatim: host).style(.tile).foregroundStyle(theme.text).lineLimit(1).truncationMode(.middle) }
                        .foregroundStyle(theme.muted)
                        .zoomPadding(.horizontal, 12)
                        .zoomFrame(minHeight: 30)
                        .background(theme.bgElevated, in: .rect(cornerRadius: Radius.small))
                        .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(theme.border) }
                        .zoomPadding(.top, 16)
                }
            }
            .multilineTextAlignment(.center)
            .zoomPadding(.horizontal, 32)
            .zoomPadding(.vertical, 24)
            .zoomFrame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { VStack(spacing: 4) { actions }.zoomPadding(.horizontal, 24).zoomPadding(.bottom, 8) }
    }
}

struct NumberedStep: View {
    let number: Int
    let text: LocalizedStringKey
    var note: LocalizedStringKey?
    @Environment(\.theme) private var theme
    init(_ number: Int, _ text: LocalizedStringKey, note: LocalizedStringKey? = nil) { (self.number, self.text, self.note) = (number, text, note) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: "\(number)").style(.rowTitle).foregroundStyle(theme.badgeText).zoomFrame(minWidth: 28, minHeight: 28)
                .background(theme.accentSubtle, in: .rect(cornerRadius: Radius.search))
            VStack(alignment: .leading, spacing: 0) {
                Text(text).style(.setting).foregroundStyle(theme.text)
                if let note { Text(note).style(.note).foregroundStyle(theme.muted) }
            }
            .zoomPadding(.top, 3)
        }
        .accessibilityElement(children: .combine)
    }
}
