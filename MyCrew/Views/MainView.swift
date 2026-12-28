import CrewKit
import SwiftUI

/// The chat with rail and list: beside it on a wide iPad, in a drawer everywhere else.
struct MainView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        GeometryReader { space in
            // Zoomed in, a wide iPad has the room of a smaller one.
            let isWide = width == .regular && space.size.width / theme.zoom > 900 && space.size.width > space.size.height
            Group { if isWide { wide } else { DrawerLayout(width: space.size.width / theme.zoom) { detail } } }
                .onChange(of: isWide, initial: true) { app.hasSidebar = isWide }
        }
        .background(theme.bg.ignoresSafeArea())
    }

    private var wide: some View {
        HStack(spacing: 0) {
            if !app.hidesSidebar {
                HStack(spacing: 8) {
                    Rail()
                    if app.place != .settings { ListPanel().zoomFrame(width: Size.listPad) }
                }
                .zoomPadding(.leading, 8)
                .zoomPadding(.bottom, 8)
                .ignoresSafeArea(edges: .bottom)
                .simultaneousGesture(swipe(opens: false))
                .transition(isStill ? .opacity : .move(edge: .leading))
            }
            detail.zoomFrame(maxWidth: .infinity)
        }
        .overlay(alignment: .leading) {
            if app.hidesSidebar { Color.clear.contentShape(.rect).zoomFrame(width: 16).gesture(swipe(opens: true)).accessibilityHidden(true) }
        }
        .animation(Motion.drawer, value: app.hidesSidebar)
    }

    private func swipe(opens: Bool) -> some Gesture {
        DragGesture(minimumDistance: 12).onEnded { value in
            let way = value.predictedEndTranslation
            guard abs(way.width) > abs(way.height) * 1.5, opens ? way.width > 100 : way.width < -100 else { return }
            app.hidesSidebar = !opens
        }
    }

    @ViewBuilder private var detail: some View {
        switch app.place {
        case .new: ChatView(chat: app.chat(ChatModel.new)).id(ChatModel.new)
        case .session(let id): ChatView(chat: app.chat(id)).id(id)
        case .bot(let id): BotChatView(id: id).id(id)
        case .settings: SettingsView()
        }
    }
}

private struct DrawerLayout<Detail: View>: View {
    /// In the app's own points, as all lengths here.
    let width: CGFloat
    @ViewBuilder let detail: Detail
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var isStill
    @GestureState(resetTransaction: Transaction(animation: Motion.drawer)) private var drag: CGFloat = 0

    /// 28 points of the chat stay visible; a narrow screen takes them from the list, not from the rail.
    private var list: CGFloat { min(Size.list, width - 28 - 8 - Size.rail - 6) }
    private var total: CGFloat { 8 + Size.rail + 6 + list + 20 }
    private var open: CGFloat { min(max((app.showsDrawer ? 1 : 0) + drag / theme.zoom / total, 0), 1) }

    var body: some View {
        ZStack(alignment: .leading) {
            detail.accessibilityHidden(app.showsDrawer)
            if !app.showsDrawer {
                Color.clear.contentShape(.rect).zoomFrame(width: 16).gesture(swipe).accessibilityHidden(true)
            }
            theme.scrim.opacity(open).ignoresSafeArea()
                .allowsHitTesting(app.showsDrawer)
                .onTapGesture { app.showsDrawer = false }
                .gesture(swipe)
                .accessibilityHidden(true)
            // Closed means gone, so nothing outside the screen can be reached.
            if app.showsDrawer || drag != 0 {
                HStack(spacing: 6) {
                    Rail()
                    ListPanel().zoomFrame(width: list).shadow(color: theme.shadow, radius: 14, y: 12)
                }
                .zoomPadding(.leading, 8)
                .zoomPadding(.bottom, 14)
                .ignoresSafeArea(edges: .bottom)
                .zoomOffset(x: isStill ? 0 : (open - 1) * total)
                .opacity(isStill ? open : 1)
                .simultaneousGesture(swipe, isEnabled: app.showsDrawer)
                .accessibilityAction(.escape) { app.showsDrawer = false }
                .transition(isStill ? .opacity : .offset(x: -total * theme.zoom))
            }
        }
        .animation(Motion.drawer, value: app.showsDrawer)
        .onChange(of: app.showsDrawer) {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .updating($drag) { value, drag, _ in if isSideways(value) || drag != 0 { drag = value.translation.width } }
            .onEnded { value in
                guard isSideways(value) else { return }
                if value.predictedEndTranslation.width > total / 3 { app.showsDrawer = true }
                if value.predictedEndTranslation.width < -total / 3 { app.showsDrawer = false }
            }
    }
    private func isSideways(_ value: DragGesture.Value) -> Bool { abs(value.translation.width) > abs(value.translation.height) * 1.5 }
}

private struct Rail: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 4) {
            Image("Logo").resizable().zoomFrame(width: 28, height: 28).clipShape(.rect(cornerRadius: Radius.small)).accessibilityHidden(true)
                .zoomPadding(.top, 13).zoomPadding(.bottom, 10)
            item("Sessions", "message-square", isOn: app.place != .settings && app.list == .sessions, needsYou: app.sessionsWait) { open(.sessions) }
            item("Bots", CrewArt.bots, isOn: app.place != .settings && app.list == .bots, needsYou: app.botsWait) { open(.bots) }
            Spacer(minLength: 0)
            Button { app.show(.settings) } label: {
                VStack(spacing: 5) {
                    Icon("user-round", 18).foregroundStyle(theme.accent).zoomFrame(width: 30, height: 30)
                        .background(theme.accent.opacity(0.1), in: .circle)
                        .overlay { Circle().strokeBorder(theme.accent.opacity(0.3)) }
                    label("Settings", isOn: app.place == .settings)
                }
                .zoomFrame(width: 60).zoomFrame(minHeight: 56)
            }
            .buttonStyle(RowButton(radius: Radius.message, isSelected: app.place == .settings))
            .accessibilityAddTraits(app.place == .settings ? .isSelected : [])
            .accessibilityShowsLargeContentViewer { Text("Settings") }
            .zoomPadding(.bottom, 8)
        }
        .zoomFrame(width: Size.rail)
        .zoomFrame(maxHeight: .infinity)
        .glass(.rect(cornerRadius: Radius.panel))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .ignoresSafeArea(.keyboard)
    }

    private func open(_ list: AppModel.List) {
        app.list = list
        // There is no list beside the settings; go back to a chat.
        if app.place == .settings {
            let isOpen = app.showsDrawer
            app.show(.new)
            app.showsDrawer = isOpen
        }
    }

    private func item(_ title: LocalizedStringKey, _ icon: String, isOn: Bool, needsYou: Bool, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 9) {
                Icon(icon, 20).foregroundStyle(isOn ? theme.accent : theme.mutedOnGlass)
                    .overlay(alignment: .topTrailing) { if needsYou { Circle().fill(theme.warn).zoomFrame(width: 8, height: 8).zoomOffset(x: 6, y: -3) } }
                label(title, isOn: isOn)
            }
            .zoomFrame(width: 60).zoomFrame(minHeight: 56)
        }
        .buttonStyle(RowButton(radius: Radius.message, isSelected: isOn))
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Text(title) }
        .accessibilityValue(needsYou ? Text("needs you") : Text(verbatim: ""))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func label(_ title: LocalizedStringKey, isOn: Bool) -> some View {
        Text(title).style(.rail).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(isOn ? theme.textStrong : theme.mutedOnGlass)
    }
}

/// Sessions or bots, on a solid panel. Title, New and Search stay in place while the rows scroll below them.
private struct ListPanel: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.isTight) private var isTight
    @ViewState private var search = ""

    var body: some View {
        // One above the other: a safe area inset would take the taps from "New" once the rows are scrolled (see `FloatingTop`).
        VStack(spacing: 0) {
            header
            Group { if app.list == .bots { BotsList(search: search) } else { SessionsList(search: search) } }
                .scrollDismissesKeyboard(.immediately)
                .zoomFrame(maxHeight: .infinity)
        }
            .background(theme.bgElevated)
            .clipShape(.rect(cornerRadius: Radius.panel))
            .overlay { RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(theme.border).allowsHitTesting(false) }
            .ignoresSafeArea(.keyboard)
            .onChange(of: app.list) { search = "" }
            .task(id: search) { if app.list == .sessions { await app.search(search) } }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if app.list == .bots { Icon(CrewArt.bots, 16).foregroundStyle(theme.textStrong) }
                Text(app.list == .bots ? "Bots" : "Sessions").style(.listTitle).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(theme.textStrong).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if app.list == .sessions {
                    Button { app.show(.new) } label: {
                        HStack(spacing: 6) { Icon("plus", 15); if !isTight { Text("New").style(.new).fixedSize() } }
                            .foregroundStyle(theme.accentFg)
                            .zoomPadding(.leading, 8).zoomPadding(.trailing, 10)
                            .zoomFrame(minHeight: 28)
                            .accentGlass()
                            .zoomFrame(minHeight: Size.tap)
                            .contentShape(.rect)
                    }
                    .buttonStyle(IconButton())
                    .disabled(!app.canAct)
                    .accessibilityLabel("New session")
                }
            }
            .zoomPadding(.leading, 6)
            .zoomFrame(minHeight: Size.tap)
            SearchField(prompt: app.list == .bots ? "Search bots…" : "Search sessions…", text: $search).zoomPadding(.top, 6).zoomPadding(.bottom, 8)
            if TroubleBar.isNeeded(app) { TroubleBar().zoomPadding(.bottom, 8) }
        }
        .zoomPadding(.horizontal, 8)
    }
}

private struct SearchField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    @Environment(\.theme) private var theme
    @FocusState private var isTyping: Bool

    var body: some View {
        HStack(spacing: 6) {
            Icon("search", 14).foregroundStyle(theme.mutedOnGlass)
            TextField(text: $text, prompt: Text(prompt).foregroundStyle(theme.mutedOnGlass)) { Text(prompt) }
                .style(.search)
                .foregroundStyle(theme.text)
                .focused($isTyping)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: { Icon("x", 14).foregroundStyle(theme.mutedOnGlass) }.buttonStyle(IconButton(width: 28, height: 32)).accessibilityLabel("Clear")
            }
        }
        .zoomPadding(.horizontal, 11)
        .zoomFrame(minHeight: 32)
        .searchGlass()
        .overlay { if isTyping { RoundedRectangle(cornerRadius: Radius.search).strokeBorder(theme.accent) } }
        .contentShape(.rect)
        .onTapGesture { isTyping = true }
    }
}
