import CrewKit
import SwiftUI

/// Connection, look and signing out; nothing else.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var themes: ThemeModel
    @Environment(\.theme) private var theme
    @AppStorage(Preference.chatScale) private var chatScale = ChatScale.normal
    @AppStorage(Preference.zoom) private var percent = AppZoom.normal
    @Environment(\.zoom) private var zoom
    @Environment(\.isTight) private var isTight
    @ViewState private var showsTheme = false
    @ViewState private var showsLicences = false
    @ViewState private var asksSignOut = false
    @ViewState private var asksForget = false
    @ViewState private var isSigningOut = false

    var body: some View {
        if showsTheme { ThemePage { showsTheme = false }.transition(.opacity) } else { page }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Settings").style(.pageTitle).foregroundStyle(theme.textStrong).accessibilityAddTraits(.isHeader)
                    .zoomPadding(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                connection
                SectionLabel("Preferences").zoomPadding(EdgeInsets(top: 12, leading: 26, bottom: 4, trailing: 26))
                Button { withAnimation(Motion.leave) { showsTheme = true } } label: {
                    row("palette", Palette.Tile.indigo, Text("Theme"), value: themes.followsMac ? Text("Same as Kiro Crew") : themes.table(themes.themeID)?.label, opens: true)
                }
                .buttonStyle(RowButton())
                appZoom
                chatSize
                SectionLabel(UIDevice.current.userInterfaceIdiom == .pad ? "This iPad" : "This iPhone").zoomPadding(EdgeInsets(top: 12, leading: 26, bottom: 4, trailing: 26))
                signOutRow
                about
            }
            .zoomFrame(maxWidth: Size.settings)
            .zoomFrame(maxWidth: .infinity)
            .zoomPadding(.bottom, 24)
            .belowFloatingTop()
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .floatingTop {
            VStack(spacing: 8) {
                TopBar()
                if TroubleBar.isNeeded(app) { TroubleBar().zoomPadding(.horizontal, 16).zoomFrame(maxWidth: Size.settings) }
            }
        }
        .background(theme.bg.ignoresSafeArea())
        .sheet(isPresented: $showsLicences) { SheetPage(title: String(localized: "Licences")) { Licences() }.themed(theme) }
        .alert("Your Mac can't confirm", isPresented: $asksForget) {
            Button("Remove here anyway", role: .destructive) { Task { await app.forget() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Without your Mac, the sign-in can only be removed from this device. On your Mac it stays valid until it runs out or you end it there.")
        }
    }

    // MARK: Connection

    private var mac: Text { app.macName.map { Text(verbatim: $0) } ?? Text("Your Mac") }

    @ViewBuilder private var connection: some View {
        SectionLabel("Connection").zoomPadding(EdgeInsets(top: 12, leading: 26, bottom: 4, trailing: 26))
        Group {
            switch app.trouble {
            case .offline: row("laptop", Palette.Tile.blue, mac, value: Text("Not reachable"))
            case .domain, .kiroCrew: row("laptop", Palette.Tile.blue, mac, value: Text("Sign-in ended"))
            case nil: row("laptop", Palette.Tile.blue, mac, value: app.isConnected ? Text("Connected") : Text("Connecting"), isGood: app.isConnected)
            }
        }
        .accessibilityElement(children: .combine)
        row("link", Palette.Tile.cyan, Text("Address"), value: Text(verbatim: app.account?.host ?? ""))
            .contextMenu { Button("Copy", image: .copy) { UIPasteboard.general.string = app.account?.host } }
            .accessibilityElement(children: .combine)
        signInRow(CrewArt.ghost, Palette.Tile.purple, "Kiro Crew", isExpired: app.trouble == .kiroCrew, way: .kiroCrew)
        if app.account?.hasFrontDoor == true { signInRow("globe", Palette.Tile.green, "Your own domain", isExpired: app.trouble == .domain, way: .domain) }
    }

    @ViewBuilder private func signInRow(_ icon: String, _ color: Color, _ title: LocalizedStringKey, isExpired: Bool, way: AppModel.SignIn) -> some View {
        if isExpired {
            Button { app.signIn = way } label: { row(icon, color, Text(title), value: Text("Expired").foregroundStyle(theme.accentText), opens: true) }.buttonStyle(RowButton())
        } else {
            row(icon, color, Text(title), value: Text("Signed in"), isGood: true).accessibilityElement(children: .combine)
        }
    }

    // MARK: Sizes

    /// The buttons have a line of their own, so they stay in reach at every size.
    private var appZoom: some View {
        let shown = Int((zoom * 100).rounded())
        return VStack(alignment: .leading, spacing: 0) {
            row("search", Palette.Tile.blue, Text("App zoom"), value: Text(verbatim: "\(percent) %")).accessibilityElement(children: .combine).accessibilityIdentifier("app-zoom")
            withReset {
                HStack(spacing: 8) {
                    stepButton("minus", "Zoom out", to: AppZoom.next(before: percent))
                    stepButton("plus", "Zoom in", to: shown < percent ? nil : AppZoom.next(after: percent))
                }
            } reset: {
                resetButton("Reset app zoom", isNeeded: percent != AppZoom.normal) { percent = AppZoom.normal }
            }
            .zoomPadding(.leading, 66).zoomPadding(.trailing, 26).zoomPadding(.bottom, 8)
            if shown < percent {
                Text("This window is too narrow for more than \(shown) %.").style(.note).foregroundStyle(theme.muted)
                    .zoomPadding(.leading, 66).zoomPadding(.trailing, 26).zoomPadding(.bottom, 8)
            }
        }
    }

    private func stepButton(_ icon: String, _ label: LocalizedStringKey, to next: Int?) -> some View {
        Button { percent = next ?? percent } label: { Icon(icon, 16) }.buttonStyle(CrewButton(.quiet)).disabled(next == nil).accessibilityLabel(label)
    }

    private var chatSize: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("type", Palette.Tile.orange, Text("Chat text size"), value: Text(verbatim: "\(chatScale) %")).accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 4) {
                Text("This is how messages look.").style(.body).foregroundStyle(theme.text)
                    .environment(\.zoom, zoom * ChatScale.factor(chatScale))
                    .fixedSize(horizontal: false, vertical: true)
                Slider(value: Binding { Double(chatScale) } set: { chatScale = ChatScale.limited($0) }, in: Double(ChatScale.range.lowerBound)...Double(ChatScale.range.upperBound)) { Text("Chat text size") }
                    .accessibilityValue(Text(verbatim: "\(chatScale) %"))
                    .zoomFrame(minHeight: Size.tap)
                withReset {
                    Text("You can also pinch with two fingers in a chat.").style(.note).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
                } reset: {
                    resetButton("Reset chat text size", isNeeded: chatScale != ChatScale.normal) { chatScale = ChatScale.normal }
                }
            }
            .zoomPadding(.leading, 66).zoomPadding(.trailing, 26).zoomPadding(.bottom, 8)
        }
    }

    /// Beside it, or below it where there is little room.
    @ViewBuilder private func withReset(@ViewBuilder _ content: () -> some View, @ViewBuilder reset: () -> some View) -> some View {
        if isTight {
            VStack(alignment: .leading, spacing: 8) {
                content()
                reset()
            }
        } else {
            HStack(spacing: 8) {
                content()
                Spacer(minLength: 0)
                reset()
            }
        }
    }

    private func resetButton(_ label: LocalizedStringKey, isNeeded: Bool, act: @escaping () -> Void) -> some View {
        Button("Reset", action: act).buttonStyle(CrewButton(.quiet)).disabled(!isNeeded).accessibilityLabel(label)
    }

    // MARK: Rows

    private func row(_ icon: String, _ color: Color, _ title: Text, value: Text?, isGood: Bool = false, opens: Bool = false) -> some View {
        HStack(spacing: 10) {
            ColorTile(icon: icon, color: color, iconSize: icon == CrewArt.ghost ? 19 : 16)
            title.style(.setting).foregroundStyle(theme.text).layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                if isGood { Icon("circle-dot", 12).foregroundStyle(theme.ok) }
                if let value { value.style(.value).foregroundStyle(theme.muted).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.7) }
                if opens { Icon("chevron-right", 15).foregroundStyle(theme.mutedStrong).zoomPadding(.leading, 4) }
            }
        }
        .zoomPadding(.horizontal, 26)
        .zoomFrame(maxWidth: .infinity, minHeight: 50)
        .contentShape(.rect)
    }

    private var signOutRow: some View {
        Button { asksSignOut = true } label: {
            HStack(spacing: 10) {
                ColorTile(icon: "log-out", color: Palette.Tile.gray)
                Text("Sign out").style(.setting).foregroundStyle(theme.dangerText)
                Spacer(minLength: 0)
                if isSigningOut { ProgressView() }
            }
            .zoomPadding(.horizontal, 26)
            .zoomFrame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(RowButton())
        .disabled(isSigningOut)
        .confirmationDialog(UIDevice.current.userInterfaceIdiom == .pad ? "Sign out of this iPad?" : "Sign out of this iPhone?", isPresented: $asksSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive, action: signOut)
            Button("Cancel", role: .cancel) {}
        } message: { Text("Your sessions stay on your Mac.") }
    }

    /// Which versions talk to each other: the first thing to know when an update broke something.
    private var about: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "MyCrew \(Self.version)" + (app.version.map { " · Kiro Crew \($0)" } ?? "")).style(.note).foregroundStyle(theme.muted)
            if let version = app.version, case .newer = Compatibility.of(version) {
                Text("This version of MyCrew was not tested with your Kiro Crew version yet. If something looks wrong, update MyCrew.")
                    .style(.note).foregroundStyle(theme.muted).zoomPadding(.top, 4)
            }
            Button("Licences") { showsLicences = true }.buttonStyle(CrewButton(.text)).zoomPadding(.leading, -16)
        }
        .zoomPadding(.horizontal, 26)
        .zoomPadding(.top, 20)
    }

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    private func signOut() {
        isSigningOut = true
        Task {
            do { try await app.signOut() } catch { asksForget = true }
            isSigningOut = false
        }
    }
}

/// The fonts and icons that came from others.
private struct Licences: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach([("Space Grotesk", "SpaceGrotesk-OFL"), ("JetBrains Mono", "JetBrainsMono-OFL"), ("Lucide", "Lucide-ISC")], id: \.0) { name, file in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: name).style(.rowTitle).foregroundStyle(theme.textStrong)
                    Text(verbatim: Self.text(file)).style(.note).foregroundStyle(theme.muted).textSelection(.enabled)
                }
            }
        }
        .zoomPadding(.horizontal, 24)
    }

    private static func text(_ file: String) -> String {
        Bundle.main.url(forResource: file, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}
