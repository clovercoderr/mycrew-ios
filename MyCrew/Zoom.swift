import SwiftUI

// THE ONE PLACE for making things larger or smaller.
//
// The environment holds one factor. `zoomPadding`, `zoomFrame`, `zoomOffset`, the stacks, the text styles and the icons multiply
// with it, so a view keeps its numbers from the design and still grows as a whole, like a web page. Views use these instead of
// SwiftUI's own `padding`, `frame` and `offset`; `HStack` and `VStack` take the place of SwiftUI's inside this app.
// A length that was measured on screen is already in real points and goes through SwiftUI's own functions.

private struct ZoomKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

extension EnvironmentValues {
    var zoom: CGFloat {
        get { self[ZoomKey.self] }
        set { self[ZoomKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// Too little room for things side by side: very large text, or a large zoom on a narrow screen.
    var isTight: Bool { dynamicTypeSize.isAccessibilitySize || horizontalSizeClass != .regular && zoom > 1.3 }
}

private extension CGFloat {
    /// Whatever is large enough for a finger stays that large.
    func zoomed(_ zoom: CGFloat) -> CGFloat { zoom < 1 && self >= Size.tap ? Swift.max(Size.tap, self * zoom) : self * zoom }
}

private struct ZoomedPadding: ViewModifier {
    let insets: EdgeInsets
    @Environment(\.zoom) private var zoom
    func body(content: Content) -> some View {
        content.padding(EdgeInsets(top: insets.top * zoom, leading: insets.leading * zoom, bottom: insets.bottom * zoom, trailing: insets.trailing * zoom))
    }
}

private struct ZoomedFrame: ViewModifier {
    let width: CGFloat?, height: CGFloat?, alignment: Alignment
    @Environment(\.zoom) private var zoom
    func body(content: Content) -> some View {
        content.frame(width: width?.zoomed(zoom), height: height?.zoomed(zoom), alignment: alignment)
    }
}

private struct ZoomedRange: ViewModifier {
    let minWidth: CGFloat?, maxWidth: CGFloat?, minHeight: CGFloat?, maxHeight: CGFloat?, alignment: Alignment
    @Environment(\.zoom) private var zoom
    func body(content: Content) -> some View {
        content.frame(minWidth: minWidth?.zoomed(zoom), maxWidth: maxWidth?.zoomed(zoom),
                               minHeight: minHeight?.zoomed(zoom), maxHeight: maxHeight?.zoomed(zoom), alignment: alignment)
    }
}

private struct ZoomedOffset: ViewModifier {
    let x: CGFloat, y: CGFloat
    @Environment(\.zoom) private var zoom
    func body(content: Content) -> some View { content.offset(x: x * zoom, y: y * zoom) }
}

extension View {
    func zoomPadding(_ insets: EdgeInsets) -> some View { modifier(ZoomedPadding(insets: insets)) }
    func zoomPadding(_ length: CGFloat) -> some View { modifier(ZoomedPadding(insets: EdgeInsets(top: length, leading: length, bottom: length, trailing: length))) }
    func zoomPadding(_ edges: Edge.Set, _ length: CGFloat) -> some View {
        modifier(ZoomedPadding(insets: EdgeInsets(top: edges.contains(.top) ? length : 0, leading: edges.contains(.leading) ? length : 0,
                                                  bottom: edges.contains(.bottom) ? length : 0, trailing: edges.contains(.trailing) ? length : 0)))
    }
    func zoomFrame(width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center) -> some View {
        modifier(ZoomedFrame(width: width, height: height, alignment: alignment))
    }
    func zoomFrame(minWidth: CGFloat? = nil, maxWidth: CGFloat? = nil, minHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, alignment: Alignment = .center) -> some View {
        modifier(ZoomedRange(minWidth: minWidth, maxWidth: maxWidth, minHeight: minHeight, maxHeight: maxHeight, alignment: alignment))
    }
    func zoomOffset(x: CGFloat = 0, y: CGFloat = 0) -> some View { modifier(ZoomedOffset(x: x, y: y)) }
}

struct HStack<Content: View>: View {
    let alignment: VerticalAlignment, spacing: CGFloat?, content: Content
    @Environment(\.zoom) private var zoom
    init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        (self.alignment, self.spacing, self.content) = (alignment, spacing, content())
    }
    var body: some View { SwiftUI.HStack(alignment: alignment, spacing: spacing.map { $0 * zoom }) { content } }
}

struct VStack<Content: View>: View {
    let alignment: HorizontalAlignment, spacing: CGFloat?, content: Content
    @Environment(\.zoom) private var zoom
    init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        (self.alignment, self.spacing, self.content) = (alignment, spacing, content())
    }
    var body: some View { SwiftUI.VStack(alignment: alignment, spacing: spacing.map { $0 * zoom }) { content } }
}

/// How large the whole app is, in percent, like the zoom of a web page. One value per device.
enum AppZoom {
    static let normal = 100, steps = [85, 90, 100, 110, 125, 150]
    /// With less than this many of its own points across, buttons would no longer fit.
    static let narrowest: CGFloat = 250

    static func next(after percent: Int) -> Int? { steps.first { $0 > percent } }
    static func next(before percent: Int) -> Int? { steps.last { $0 < percent } }

    /// What is shown: the chosen value, or less where the window is too narrow for it.
    static func factor(_ percent: Int, width: CGFloat) -> CGFloat {
        let wanted = CGFloat(min(max(percent, steps[0]), steps[steps.count - 1])) / 100
        return width > 0 && wanted > 1 ? min(wanted, max(1, width / narrowest)) : wanted
    }
}

/// How large the conversation is, in percent of its normal size. One value per device, on top of the text size set in iOS.
@MainActor
enum ChatScale {
    static let normal = 100, range = 85...200
    /// iPhone messages are 16 points at 100 %. The design's 14 are for the larger screen of an iPad.
    static let base: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 1 : 16 / TextStyle.body.size

    static func limited(_ percent: Double) -> Int { min(max(Int(percent.rounded()), range.lowerBound), range.upperBound) }
    static func factor(_ percent: Int) -> CGFloat { base * CGFloat(percent) / 100 }

    /// Builds 1 to 3 had four fixed choices, kept as steps of the system's text size.
    static func takeOver(_ store: UserDefaults = .standard) {
        guard let old = store.object(forKey: "chatTextSize") as? Int else { return }
        store.removeObject(forKey: "chatTextSize")
        if store.object(forKey: Preference.chatScale) == nil, let percent = [-1: 90, 2: 125, 4: 165][old] { store.set(percent, forKey: Preference.chatScale) }
    }
}
