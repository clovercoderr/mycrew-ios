import CrewKit
import SwiftUI

/// SwiftUI's property wrapper by its own name. Xcode 27 also has a macro called `State`, and macros cannot run when the
/// app is built inside a sandbox. Where macros run, `@State` does the same.
typealias ViewState = SwiftUI.State

@main
struct MyCrewApp: App {
    @StateObject private var app: AppModel
    @StateObject private var themes: ThemeModel
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        TestSupport.prepare()
        #endif
        ChatScale.takeOver()
        let themes = ThemeModel()
        _themes = StateObject(wrappedValue: themes)
        _app = StateObject(wrappedValue: AppModel(themes: themes))
    }

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                .environmentObject(app)
                .environmentObject(themes)
                .task(id: phase) {
                    switch phase {
                    case .active: await app.activate()
                    case .background: app.deactivate()
                    default: break
                    }
                }
        }
        .commands { ViewCommands(app: app) }
    }
}

/// The view menu and its keys, on every page.
private struct ViewCommands: Commands {
    let app: AppModel
    @AppStorage(Preference.zoom) private var zoom = AppZoom.normal

    var body: some Commands {
        CommandGroup(replacing: .sidebar) {
            Button("Sidebar") { app.toggleLists() }.keyboardShortcut("s", modifiers: [.command, .control])
            Button("Side panel") { app.togglePanel() }.keyboardShortcut("i", modifiers: [.command, .control])
            Button("Zoom in") { zoom = AppZoom.next(after: zoom) ?? zoom }.keyboardShortcut("+")
            Button("Zoom out") { zoom = AppZoom.next(before: zoom) ?? zoom }.keyboardShortcut("-")
            Button("Actual size") { zoom = AppZoom.normal }.keyboardShortcut("0")
        }
    }
}

/// Settings kept on this device.
enum Preference {
    static let theme = "theme"
    static let zoom = "zoom"
    static let chatScale = "chatScale"
    static let hidesSidebar = "hidesSidebar"
    static let panelWidth = "panelWidth"
    static let dictation = "dictationLanguage"

    static func load<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    static func save(_ value: some Encodable, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key) }
}
