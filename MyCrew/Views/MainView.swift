import CrewKit
import SwiftUI

/// The chat with rail and list: beside it on a wide iPad, in a drawer everywhere else.
struct MainView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.accessibilityReduceMotion) private var isStill
    /// The panel's width while the person drags its edge.
    @ViewState private var dragged: CGFloat?

    var body: some View {
        GeometryReader { space in
            // Zoomed in, a wide iPad has the room of a smaller one.
            let isWide = width == .regular && space.size.width / theme.zoom > 900 && space.size.width > space.size.height
            Group { if isWide { wide(space.size.width / theme.zoom) } else { DrawerLayout(width: space.size.width / theme.zoom) { detail } } }
                .onChange(of: isWide, initial: true) { app.hasSidebar = isWide }
                .onChange(of: space.size.width / theme.zoom, initial: true) { app.hasRoomForAll = PanelSize.fits(in: space.size.width / theme.zoom - Self.sidebar) }
        }
        .background(theme.bg.ignoresSafeArea())
    }

    /// Rail and list with the gaps around them.
    private static let sidebar = 8 + Size.rail + 8 + Size.listPad

    private func wide(_ window: CGFloat) -> some View {
        let row = window - (app.showsLists ? Self.sidebar : 0)
        let width = PanelSize.width(dragged.map(Double.init) ?? app.panelWidth, in: row)
        return HStack(spacing: 0) {
            if app.showsLists {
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
                .overlay(alignment: .trailing) {
                    if app.openChat != nil, !app.isPanelOpen { Color.clear.contentShape(.rect).zoomFrame(width: 16).gesture(edge).accessibilityHidden(true) }
                }
            if app.isPanelOpen, let chat = app.openChat {
                SidePanel(chat: chat, isOver: false).id(chat)
                    .shadow(color: .black.opacity(theme.isDark ? 0.3 : 0.06), radius: 9)
                    .zoomFrame(width: width)
                    .overlay(alignment: .leading) { PanelGrip(width: width, row: row, dragged: $dragged).zoomOffset(x: -16) }
                    .zoomPadding([.leading, .trailing, .bottom], PanelSize.gap)
                    .ignoresSafeArea(edges: .bottom)
                    .transition(isStill ? .opacity : .offset(x: (width + 2 * PanelSize.gap) * theme.zoom))
            }
        }
        .overlay(alignment: .leading) {
            if !app.showsLists { Color.clear.contentShape(.rect).zoomFrame(width: 16).gesture(swipe(opens: true)).accessibilityHidden(true) }
        }
        .animation(Motion.drawer, value: app.showsLists)
        .animation(Motion.drawer, value: app.isPanelOpen)
    }

    /// Only opens: beside the panel its own grip closes it.
    private var edge: some Gesture {
        DragGesture(minimumDistance: 12).onEnded { value in
            let way = value.predictedEndTranslation
            if way.width < -100, abs(way.width) > abs(way.height) * 1.5 { app.openPanel() }
        }
    }

    private func swipe(opens: Bool) -> some Gesture {
        DragGesture(minimumDistance: 12).onEnded { value in
            let way = value.predictedEndTranslation
            guard abs(way.width) > abs(way.height) * 1.5, opens ? way.width > 100 : way.width < -100 else { return }
            if opens != app.showsLists { app.toggleLists() }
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
            detail.accessibilityHidden(app.showsDrawer || app.showsPanel)
            if let chat = app.openChat { PanelOver(chat: chat, window: width).id(chat) }
            if !app.showsDrawer, !app.showsPanel {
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
                .background { if app.showsDrawer { EscapeKey(act: app.stepBack).accessibilityHidden(true) } }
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
        .overlay {
            if UIDevice.isPhone, let worker = app.shownWorker {
                WorkerPage(worker: worker).id(worker).transition(isStill ? .opacity : .move(edge: .trailing))
            }
        }
        .overlay {
            if UIDevice.isPhone, let file = app.shownFile {
                FilePage(first: file, place: .phone).id(file)
                    .background { EscapeKey(act: app.stepBack).accessibilityHidden(true) }
                    .transition(isStill ? .opacity : .move(edge: .trailing))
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

/// Icons without words. VoiceOver says their names, and a long press shows them large for people who set large text.
private struct Rail: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 4) {
            Image("Logo").resizable().zoomFrame(width: 34, height: 34).clipShape(.rect(cornerRadius: Radius.small)).accessibilityHidden(true)
                .zoomPadding(.top, 12).zoomPadding(.bottom, 6)
            item("Sessions", "message-square", isOn: app.place != .settings && app.list == .sessions, needsYou: app.sessionsWait) { open(.sessions) }
            item("Bots", CrewArt.bots, isOn: app.place != .settings && app.list == .bots, needsYou: app.botsWait) { open(.bots) }
            Spacer(minLength: 0)
            button("Settings", isOn: app.place == .settings) { app.show(.settings) } icon: {
                Icon("user-round", 18).foregroundStyle(theme.accent).zoomFrame(width: 30, height: 30)
                    .background(theme.accent.opacity(0.1), in: .circle)
                    .overlay { Circle().strokeBorder(theme.accent.opacity(0.3)) }
            }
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
        button(title, isOn: isOn, act: act) {
            Icon(icon, 20).foregroundStyle(isOn ? theme.accent : theme.mutedOnGlass)
                .overlay(alignment: .topTrailing) { if needsYou { Circle().fill(theme.warn).zoomFrame(width: 8, height: 8).zoomOffset(x: 6, y: -3) } }
        }
        .accessibilityValue(needsYou ? Text("needs you") : Text(verbatim: ""))
    }

    private func button(_ title: LocalizedStringKey, isOn: Bool, act: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: act) { icon().zoomFrame(width: Size.tap, height: Size.tap) }
            .buttonStyle(RowButton(radius: Radius.option, isSelected: isOn))
            .accessibilityLabel(title)
            .accessibilityShowsLargeContentViewer { Text(title) }
            .accessibilityAddTraits(isOn ? .isSelected : [])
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
