import CrewKit
import SwiftUI

/// What belongs to the open chat: beside it on a wide iPad, over it everywhere else.
struct SidePanel: View {
    let chat: String
    /// It covers the chat and has its own button to close it.
    let isOver: Bool
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                strip(hasWords: true)
                strip(hasWords: false)
            }
            .zoomPadding([.top, .horizontal], 8)
            .background(alignment: .bottom) { theme.border.zoomFrame(height: 1) }
            .background(theme.bgElevated)
            content.zoomFrame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.bg)
        .clipShape(.rect(cornerRadius: Radius.panel))
        .overlay { RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(theme.border).allowsHitTesting(false) }
        .ignoresSafeArea(.keyboard)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isOver ? .isModal : [])
        .accessibilityAction(.escape) { app.closePanel() }
        .accessibilityIdentifier("side panel")
    }

    // MARK: Tabs

    private func strip(hasWords: Bool) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) { ForEach(PanelTab.allCases, id: \.self) { tab($0, hasWords: hasWords) } }
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isTabBar)
            Spacer(minLength: 0)
            if isOver {
                Button { app.closePanel() } label: { Icon("x", 16).foregroundStyle(theme.muted) }.buttonStyle(IconButton()).accessibilityLabel("Close side panel")
            }
        }
        .zoomFrame(minHeight: Size.tap)
    }

    private func tab(_ tab: PanelTab, hasWords: Bool) -> some View {
        let isOn = tab == app.panelTab, needsYou = tab == .crew && !isOn && app.crewNeedsYou(chat)
        return Button { app.choose(tab) } label: {
            HStack(spacing: 6) {
                Icon(tab.icon, 16)
                    .overlay(alignment: .topTrailing) { if needsYou { Dot().zoomOffset(x: 8, y: -8) } }
                if isOn, hasWords { Text(tab.title).style(.card).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(isOn ? theme.accentText : theme.muted)
            .zoomPadding(.horizontal, isOn ? 12 : 0)
            .zoomFrame(minWidth: Size.tap, minHeight: Size.tap)
            .background { if isOn { TabShape(radius: Radius.option).fill(theme.bg).overlay { TabShape(radius: Radius.option).stroke(theme.border) } } }
            .contentShape(.rect)
        }
        .buttonStyle(IconButton())
        .accessibilityLabel(tab.title)
        .accessibilityValue(needsYou ? Text("needs you") : Text(verbatim: ""))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        // On iPhone the worker's chat has the whole screen, see `WorkerPage`.
        if let worker = app.shownWorker, !UIDevice.isPhone {
            VStack(spacing: 0) {
                WorkerBar(worker: worker)
                ChatView(chat: app.chat(worker), isViewOnly: true)
            }
            .background { EscapeKey(act: app.stepBack).accessibilityHidden(true) }
            .id(worker)
            .transition(isStill ? .opacity : .opacity.combined(with: .offset(x: 24 * theme.zoom)))
        } else if let file = app.shownFile, !UIDevice.isPhone {
            FilePage(first: file, place: .panel)
                .background { EscapeKey(act: app.stepBack).accessibilityHidden(true) }
                .id(file)
                .transition(isStill ? .opacity : .opacity.combined(with: .offset(x: 24 * theme.zoom)))
        } else {
            let project = app.summary(chat)?.project
            switch app.panelTab {
            case .crew: CrewTab(chat: app.chat(chat)).transition(.opacity)
            case .files: FilesTab(files: app.files(of: chat), project: project).transition(.opacity)
            case .changes: ChangesTab(files: app.files(of: chat), project: project).transition(.opacity)
            }
        }
    }
}

extension PanelTab {
    var title: LocalizedStringKey {
        switch self {
        case .crew: "Crew"
        case .files: "Files"
        case .changes: "Changes"
        }
    }

    var icon: String {
        switch self {
        case .crew: "zap"
        case .files: "folders"
        case .changes: "file-diff"
        }
    }
}

extension UIDevice {
    static var isPhone: Bool { current.userInterfaceIdiom == .phone }
}

/// Round on top and open below, where the content goes on.
private struct TabShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: radius)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }
}

/// Somebody waits for the person.
struct Dot: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Circle().fill(theme.warn).zoomFrame(width: 9, height: 9).zoomPadding(2).background(theme.bgElevated, in: .circle)
    }
}

/// The line under the tabs while something from a tab is open.
struct PanelBar<Name: View>: View {
    let back: LocalizedStringKey, spokenBack: LocalizedStringKey
    let act: () -> Void
    @ViewBuilder let name: Name
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 4) {
            Button(action: act) {
                HStack(spacing: 4) {
                    Icon("chevron-left", 18)
                    Text(back).style(.card).lineLimit(1).fixedSize()
                }
                .foregroundStyle(theme.accentText)
            }
            .buttonStyle(IconButton())
            .accessibilityLabel(spokenBack)
            name
            Spacer(minLength: 0)
        }
        .zoomPadding(.leading, 8).zoomPadding(.trailing, 4)
        .zoomFrame(minHeight: 48)
        .background(alignment: .bottom) { theme.border.zoomFrame(height: 1) }
    }
}

/// Icon, title and a sentence in the middle of an empty tab.
struct PanelHint: View {
    let icon: String
    let title: LocalizedStringKey
    var text: Text?
    var action: LocalizedStringKey?
    var act: () -> Void = {}
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 6) {
            Icon(icon, 24).foregroundStyle(theme.muted).zoomPadding(.bottom, 6)
            Text(title).style(.panelTitle).foregroundStyle(theme.textStrong)
            if let text { text.style(.panelText).foregroundStyle(theme.muted) }
            if let action { Button(action, action: act).buttonStyle(CrewButton(.quiet)).zoomPadding(.top, 8) }
        }
        .multilineTextAlignment(.center)
        .zoomPadding(24)
    }
}

/// Takes the keyboard while something lies over the chat or is open in the panel, because Escape without a
/// Command key reaches only whoever has the keyboard. It never shows the keyboard on screen.
struct EscapeKey: UIViewRepresentable {
    let act: () -> Void

    final class Catcher: UIView {
        var act: () -> Void = {}
        override var canBecomeFirstResponder: Bool { true }
        override var keyCommands: [UIKeyCommand]? {
            let key = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escape))
            key.wantsPriorityOverSystemBehavior = true
            return [key]
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            // After the text field has let go.
            if window != nil { Task { becomeFirstResponder() } }
        }
        @objc private func escape() { act() }
    }

    func makeUIView(context: Context) -> Catcher { Catcher() }
    func updateUIView(_ view: Catcher, context: Context) { view.act = act }
}

// MARK: Places

/// Between chat and panel: drag for another width, far to the right to close, tap twice for the standard.
struct PanelGrip: View {
    let width: CGFloat, row: CGFloat
    /// The width under the finger.
    @Binding var dragged: CGFloat?
    /// The width when the finger came down.
    @ViewState private var start: CGFloat?
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        Capsule().fill(dragged == nil ? theme.borderStrong : theme.accent).zoomFrame(width: 4, height: 36)
            .zoomFrame(width: 24).zoomFrame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(TapGesture(count: 2).onEnded { app.setPanelWidth(nil) })
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    if start == nil { start = width }
                    dragged = wanted(value)
                }
                .onEnded { value in
                    let wanted = wanted(value)
                    (dragged, start) = (nil, nil)
                    if wanted < PanelSize.least - 80 { app.closePanel() } else { app.setPanelWidth(PanelSize.width(wanted, in: row)) }
                })
            .accessibilityElement()
            .accessibilityLabel("Resize panel")
            .accessibilityValue(Text(verbatim: "\(Int(width))"))
            .accessibilityAdjustableAction { app.setPanelWidth(PanelSize.width(width + ($0 == .increment ? 40 : -40), in: row)) }
    }

    private func wanted(_ value: DragGesture.Value) -> CGFloat { (start ?? width) - value.translation.width / theme.zoom }
}

/// A panel that slides in from the right over the dimmed chat.
struct PanelOver: View {
    let chat: String
    /// Of the window, in the app's own points.
    let window: CGFloat
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var isStill
    @GestureState(resetTransaction: Transaction(animation: Motion.drawer)) private var drag: CGFloat = 0

    private var width: CGFloat { UIDevice.isPhone ? window - PanelSize.uncovered : min(PanelSize.over, window - PanelSize.uncovered) }
    private var total: CGFloat { width + 28 }
    private var open: CGFloat { min(max((app.showsPanel ? 1 : 0) - drag / theme.zoom / total, 0), 1) }

    var body: some View {
        ZStack(alignment: .trailing) {
            if !app.showsPanel, !app.showsDrawer {
                Color.clear.contentShape(.rect).zoomFrame(width: 16).gesture(swipe).accessibilityHidden(true)
            }
            theme.scrim.opacity(open).ignoresSafeArea()
                .allowsHitTesting(app.showsPanel)
                .onTapGesture { app.closePanel() }
                .gesture(swipe)
                .accessibilityHidden(true)
            if app.showsPanel || drag != 0 {
                SidePanel(chat: chat, isOver: true)
                    // Not while it is only being dragged: opening takes the keyboard from everybody once.
                    .background { if app.showsPanel { EscapeKey(act: app.stepBack).accessibilityHidden(true) } }
                    .shadow(color: theme.shadow, radius: 14, y: 12)
                    .zoomFrame(width: width)
                    .zoomPadding(.trailing, 8)
                    .zoomPadding(.bottom, 14)
                    .ignoresSafeArea(edges: .bottom)
                    .zoomOffset(x: isStill ? 0 : (1 - open) * total)
                    .opacity(isStill ? open : 1)
                    .simultaneousGesture(swipe, isEnabled: app.showsPanel)
                    .transition(isStill ? .opacity : .offset(x: total * theme.zoom))
            }
        }
        .animation(Motion.drawer, value: app.showsPanel)
        .onChange(of: app.showsPanel) { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($drag) { value, drag, _ in if isSideways(value) || drag != 0 { drag = value.translation.width } }
            .onEnded { value in
                guard isSideways(value) else { return }
                if value.predictedEndTranslation.width < -total / 3 { app.openPanel() }
                if value.predictedEndTranslation.width > total / 3 { app.closePanel() }
            }
    }

    private func isSideways(_ value: DragGesture.Value) -> Bool { abs(value.translation.width) > abs(value.translation.height) * 1.5 }
}
