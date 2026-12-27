import CrewKit
import SwiftUI

/// Connection, look and signing out; nothing else.
struct SettingsView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var themes: ThemeModel
    @Environment(\.theme) private var theme
    @AppStorage(Preference.textSize) private var textSize = ChatTextSize.same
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
                    .padding(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 16))
                connection
                SectionLabel("Preferences").padding(EdgeInsets(top: 12, leading: 26, bottom: 4, trailing: 26))
                Button { withAnimation(Motion.leave) { showsTheme = true } } label: {
                    row("palette", Palette.Tile.indigo, Text("Theme"), value: themes.followsMac ? Text("Same as Kiro Crew") : themes.table(themes.themeID)?.label, opens: true)
                }
                .buttonStyle(RowButton())
                Menu {
                    Picker("Chat text size", selection: $textSize) { ForEach(ChatTextSize.allCases) { Text($0.label).tag($0) } }
                } label: { row("type", Palette.Tile.orange, Text("Chat text size"), value: Text(textSize.label), opens: true) }
                    .buttonStyle(RowButton())
                SectionLabel(UIDevice.current.userInterfaceIdiom == .pad ? "This iPad" : "This iPhone").padding(EdgeInsets(top: 12, leading: 26, bottom: 4, trailing: 26))
                signOutRow
                about
            }
            .frame(maxWidth: Size.settings)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
            .belowFloatingTop()
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .floatingTop {
            VStack(spacing: 8) {
                TopBar()
                if TroubleBar.isNeeded(app) { TroubleBar().padding(.horizontal, 16).frame(maxWidth: Size.settings) }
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
        SectionLabel("Connection").padding(EdgeInsets(top: 12, leading: 26, bottom: 4, trailing: 26))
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

    // MARK: Rows

    private func row(_ icon: String, _ color: Color, _ title: Text, value: Text?, isGood: Bool = false, opens: Bool = false) -> some View {
        HStack(spacing: 10) {
            ColorTile(icon: icon, color: color, iconSize: icon == CrewArt.ghost ? 19 : 16)
            title.style(.setting).foregroundStyle(theme.text).layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                if isGood { Icon("circle-dot", 12).foregroundStyle(theme.ok) }
                if let value { value.style(.value).foregroundStyle(theme.muted).lineLimit(1).truncationMode(.middle) }
                if opens { Icon("chevron-right", 15).foregroundStyle(theme.mutedStrong).padding(.leading, 4) }
            }
        }
        .padding(.horizontal, 26)
        .frame(maxWidth: .infinity, minHeight: 50)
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
            .padding(.horizontal, 26)
            .frame(minHeight: 50)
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
                    .style(.note).foregroundStyle(theme.muted).padding(.top, 4)
            }
            Button("Licences") { showsLicences = true }.buttonStyle(CrewButton(.text)).padding(.leading, -16)
        }
        .padding(.horizontal, 26)
        .padding(.top, 20)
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
        .padding(.horizontal, 24)
    }

    private static func text(_ file: String) -> String {
        Bundle.main.url(forResource: file, withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
}
