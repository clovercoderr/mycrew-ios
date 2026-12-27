import CrewKit
import SwiftUI

struct RootView: View {
    @ObservedObject var app: AppModel
    @StateObject private var connector: Connector
    @EnvironmentObject private var themes: ThemeModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    init(app: AppModel) {
        self.app = app
        _connector = StateObject(wrappedValue: Connector(app: app))
    }

    var body: some View {
        let theme = themes.palette(themes.scheme ?? scheme, highContrast: contrast == .increased)
        Group {
            if !app.isReady {
                theme.bg.ignoresSafeArea()
            } else if app.account == nil {
                ConnectView(connector: connector)
            } else {
                MainView()
            }
        }
        .sheet(item: $app.signIn) { way in
            Group {
                switch way {
                case .domain:
                    if let base = app.base {
                        DomainPage(base: base) { result in
                            app.signIn = nil
                            if case .passed(let pass) = result { Task { await app.didPassDomain(pass) } }
                        }
                    }
                case .kiroCrew: ConnectView(connector: connector) { app.signIn = nil; connector.cancel() }
                }
            }
            .themed(theme)
        }
        .fullScreenCover(item: $app.openedFile) { FilePage(first: $0).themed(theme) }
        .themed(theme)
        .preferredColorScheme(themes.scheme)
        .animation(Motion.theme, value: theme)
        // Only links pressed in chats may leave the app, and only to the web or mail.
        .environment(\.openURL, OpenURLAction { url in
            url.mayOpen || url.scheme == "app-settings" ? .systemAction : .discarded
        })
    }
}

extension View {
    func themed(_ theme: Palette) -> some View { foregroundStyle(theme.text).tint(theme.accent).environment(\.theme, theme) }
}
