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
    }
}

/// Settings kept on this device.
enum Preference {
    static let theme = "theme"
    static let textSize = "chatTextSize"
    static let dictation = "dictationLanguage"

    static func load<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    static func save(_ value: some Encodable, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key) }
}

@MainActor
enum ChatTextSize: Int, CaseIterable, Identifiable {
    case smaller = -1, same = 0, larger = 2, veryLarge = 4
    nonisolated var id: Int { rawValue }
    var label: LocalizedStringKey {
        switch self {
        case .smaller: "Smaller"
        case .same: UIDevice.current.userInterfaceIdiom == .pad ? "Same as iPad" : "Same as iPhone"
        case .larger: "Larger"
        case .veryLarge: "Very large"
        }
    }
    func applied(to size: DynamicTypeSize) -> DynamicTypeSize {
        let all = DynamicTypeSize.allCases
        guard let index = all.firstIndex(of: size) else { return size }
        return all[min(max(index + rawValue, 0), all.count - 1)]
    }
}
