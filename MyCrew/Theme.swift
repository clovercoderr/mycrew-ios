import SwiftUI
import UIKit

/// The colours of the theme that is on, by token name. Views hold no colour values of their own.
struct Palette: Equatable {
    let isDark: Bool
    let bg, bgAccent, bgElevated, bgHover, card: Color
    let text, textStrong, muted, mutedOnGlass, mutedOnSelected, mutedStrong: Color
    let border, borderStrong: Color
    let accent, accentFg, accentSubtle, accentText, badgeText: Color
    let ok, okText, warn, warnText, pillText, pillBg, danger, dangerText, infoText: Color
    let codeKey, diffAddBg, diffAddText, diffDelBg: Color
    /// Own messages need a line where the theme gives them the page's colour.
    let cardNeedsBorder: Bool
    /// The app zoom. It travels with the colours, so every page and sheet has both.
    var zoom: CGFloat = 1

    init(_ table: [String: RGBA], isDark: Bool) {
        func color(_ name: String) -> Color { table[name]?.color ?? (isDark ? .white : .black) }
        self.isDark = isDark
        (bg, bgAccent, bgElevated, bgHover, card) = (color("bg"), color("bgAccent"), color("bgElevated"), color("bgHover"), color("card"))
        (text, textStrong, muted) = (color("text"), color("textStrong"), color("muted"))
        (mutedOnGlass, mutedOnSelected, mutedStrong) = (color("mutedOnGlass"), color("mutedOnSelected"), color("mutedStrong"))
        (border, borderStrong) = (color("border"), color("borderStrong"))
        (accent, accentFg, accentSubtle) = (color("accent"), color("accentFg"), color("accentSubtle"))
        (accentText, badgeText) = (color("accentText"), color("badgeText"))
        (ok, okText, warn, warnText) = (color("ok"), color("okText"), color("warn"), color("warnText"))
        (pillText, pillBg) = (color("pillText"), color("pillBg"))
        (danger, dangerText, infoText) = (color("danger"), color("dangerText"), color("infoText"))
        (codeKey, diffAddBg, diffAddText, diffDelBg) = (color("codeKey"), color("diffAddBg"), color("diffAddText"), color("diffDelBg"))
        cardNeedsBorder = table["card"] == table["bg"]
    }

    var shadow: Color { .black.opacity(isDark ? 0.45 : 0.12) }
    var scrim: Color { .black.opacity(0.25) }
    /// The knob of a switch.
    var knob: Color { isDark ? RGBA("#282A36")?.color ?? .black : .white }
    /// Behind the white letters of Apple's paste button, which only works while they are easy to read.
    static let paste = Color(red: 0.43, green: 0.16, blue: 0.85)
    /// The camera screen looks the same in every theme.
    static let camera = Color.black, onCamera = Color.white, scanFrame = Color(red: 0.835, green: 0.675, blue: 1)
    /// Behind the first letter of a bot; all dark enough for white.

    /// Settings tiles: white on iOS's own colours, the same in every theme.
    enum Tile {
        static let blue = pair("#007AFF", "#0A84FF"), cyan = pair("#32ADE6", "#40C8E0"), purple = pair("#AF52DE", "#BF5AF2"), green = pair("#34C759", "#30D158")
        static let indigo = pair("#5856D6", "#5E5CE6"), orange = pair("#FF9500", "#FF9F0A"), gray = pair("#8E8E93", "#8E8E93")

        private static func pair(_ light: String, _ dark: String) -> Color {
            let (light, dark) = (UIColor(RGBA(light)?.color ?? .gray), UIColor(RGBA(dark)?.color ?? .gray))
            return Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
        }
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette(ThemeTable.builtIn("dracula")?.dark ?? [:], isDark: true)
}

extension EnvironmentValues {
    var theme: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

// MARK: Type

/// Every size of text, as "size / line height" in points at the standard text size. All grow with Dynamic Type.
struct TextStyle {
    let size: CGFloat, line: CGFloat, weight: CGFloat
    var spacing: CGFloat = 0
    var relative: Font.TextStyle = .body
    var isMono = false
    /// Capitals, as over a group of settings.
    var isCapitals = false

    static let body = TextStyle(size: 14, line: 21, weight: 400)
    static let title = TextStyle(size: 15, line: 23, weight: 600, relative: .headline)
    static let listTitle = TextStyle(size: 14, line: 20, weight: 600, spacing: 0.56, relative: .headline)
    static let rowTitle = TextStyle(size: 13, line: 20, weight: 600, relative: .subheadline)
    static let row = TextStyle(size: 11, line: 16, weight: 400, relative: .caption)
    static let rowStatus = TextStyle(size: 11, line: 16, weight: 500, relative: .caption)
    static let rowName = TextStyle(size: 11, line: 12, weight: 600, relative: .caption2)
    static let rowTime = TextStyle(size: 11, line: 12, weight: 400, relative: .caption2)
    static let panelTitle = TextStyle(size: 14, line: 20, weight: 600, relative: .subheadline)
    static let panelText = TextStyle(size: 13, line: 19, weight: 400, relative: .subheadline)
    static let panelNote = TextStyle(size: 12, line: 17, weight: 400, relative: .footnote)
    static let fileName = TextStyle(size: 13, line: 18, weight: 500, relative: .subheadline)
    static let fileFolder = TextStyle(size: 11, line: 15, weight: 400, relative: .caption)
    static let new = TextStyle(size: 12, line: 18, weight: 600, relative: .footnote)
    static let search = TextStyle(size: 13, line: 20, weight: 400, relative: .subheadline)
    static let code = TextStyle(size: 12, line: 20, weight: 400, relative: .footnote, isMono: true)
    static let thinking = TextStyle(size: 13, line: 18, weight: 400, relative: .footnote, isMono: true)
    static let small = TextStyle(size: 12, line: 20, weight: 400, relative: .footnote)
    static let smallStrong = TextStyle(size: 12, line: 20, weight: 600, relative: .footnote)
    static let tableHead = TextStyle(size: 13, line: 20, weight: 600, relative: .subheadline)
    static let quote = TextStyle(size: 13, line: 20, weight: 400, relative: .subheadline)
    static let tile = TextStyle(size: 11.5, line: 16, weight: 500, relative: .caption)
    static let segment = TextStyle(size: 12, line: 16, weight: 500, relative: .footnote)
    static let card = TextStyle(size: 13, line: 20, weight: 500, relative: .subheadline)
    static let note = TextStyle(size: 12, line: 18, weight: 400, relative: .footnote)
    static let button = card
    static let bigButton = TextStyle(size: 15, line: 20, weight: 500)
    static let badge = TextStyle(size: 11, line: 17, weight: 600, spacing: 0.55, relative: .caption, isCapitals: true)
    static let tag = TextStyle(size: 11, line: 17, weight: 600, relative: .caption)
    static let plateName = TextStyle(size: 12.5, line: 15.6, weight: 600, relative: .footnote)
    static let plateState = TextStyle(size: 11, line: 14, weight: 400, relative: .caption)
    static let day = TextStyle(size: 11.5, line: 16, weight: 400, relative: .caption)
    static let pageTitle = TextStyle(size: 24, line: 32, weight: 700, spacing: -0.6, relative: .title)
    static let section = TextStyle(size: 11, line: 17, weight: 500, spacing: 0.55, relative: .caption, isCapitals: true)
    static let setting = TextStyle(size: 14, line: 22, weight: 500)
    static let value = TextStyle(size: 14, line: 22, weight: 400)
    static let appName = TextStyle(size: 30, line: 38, weight: 300, relative: .title)
    static let start = TextStyle(size: 29, line: 38, weight: 300, relative: .title)
    static let stateTitle = TextStyle(size: 26, line: 34, weight: 300, relative: .title)
    static func heading(_ level: Int) -> TextStyle {
        switch level {
        case 1: TextStyle(size: 20, line: 28, weight: 600, relative: .title2)
        case 2: TextStyle(size: 18, line: 26, weight: 600, relative: .title3)
        case 3: TextStyle(size: 16, line: 24, weight: 600)
        default: TextStyle(size: 14, line: 21, weight: 600)
        }
    }

    func bold() -> TextStyle { TextStyle(size: size, line: line, weight: 600, spacing: spacing, relative: relative, isMono: isMono) }
    /// The same place in the line, in the font for code.
    func mono() -> TextStyle { TextStyle(size: size - 1, line: line, weight: 400, relative: relative, isMono: true) }

    /// `size` is the size after Dynamic Type.
    @MainActor func font(_ size: CGFloat) -> Font { Font(uiFont(size)) }

    /// Neither font has an italic, so its letters are leaned over.
    @MainActor func uiFont(_ size: CGFloat, isSlanted: Bool) -> UIFont {
        let font = uiFont(size)
        guard isSlanted else { return font }
        return UIFont(descriptor: font.fontDescriptor.withMatrix(CGAffineTransform(a: 1, b: 0, c: 0.2, d: 1, tx: 0, ty: 0)), size: size)
    }

    @MainActor func uiFont(_ size: CGFloat) -> UIFont {
        let name = isMono ? weight > 400 ? "JetBrainsMono-Medium" : "JetBrainsMono-Regular" : "SpaceGrotesk-Light"
        if let known = Self.fonts["\(name) \(weight) \(size)"] { return known }
        var attributes: [UIFontDescriptor.AttributeName: Any] = [.name: name]
        // One file holds all weights of Space Grotesk; "wght" is the name of that axis.
        if !isMono { attributes[UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)] = [0x7767_6874: weight] }
        let font = UIFont(descriptor: UIFontDescriptor(fontAttributes: attributes), size: size)
        Self.fonts["\(name) \(weight) \(size)"] = font
        return font
    }

    @MainActor private static var fonts: [String: UIFont] = [:]

    /// Points between lines beyond what the font brings itself.
    var extraLine: CGFloat { max(0, line - size * (isMono ? 1.32 : 1.276)) }
}

private struct Styled: ViewModifier {
    let style: TextStyle
    @ScaledMetric private var size: CGFloat
    @ScaledMetric private var extra: CGFloat
    @Environment(\.zoom) private var zoom

    init(_ style: TextStyle) {
        self.style = style
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relative)
        _extra = ScaledMetric(wrappedValue: style.extraLine, relativeTo: style.relative)
    }

    func body(content: Content) -> some View {
        content
            .font(style.font(size * zoom))
            .tracking(style.spacing * zoom)
            .textCase(style.isCapitals ? .uppercase : nil)
            .lineSpacing(extra * zoom)
            .zoomPadding(.vertical, extra / 2)
    }
}

extension View {
    func style(_ style: TextStyle) -> some View { modifier(Styled(style)) }
}

// MARK: Sizes

/// Corners grow with the app zoom.
@MainActor
enum Radius {
    static var zoom: CGFloat = 1
    static var badge: CGFloat { 4 * zoom }
    static var small: CGFloat { 8 * zoom }
    static var search: CGFloat { 10 * zoom }
    static var option: CGFloat { 12 * zoom }
    static var plate: CGFloat { 15 * zoom }
    static var message: CGFloat { 16 * zoom }
    static var signIn: CGFloat { 18 * zoom }
    static var panel: CGFloat { 20 * zoom }
    static var card: CGFloat { 22 * zoom }
    static var line: CGFloat { 23 * zoom }
    static var scan: CGFloat { 24 * zoom }
    /// Of its size, as iOS rounds app icons.
    static let appIcon: CGFloat = 0.225
}

enum Size {
    /// The smallest thing a finger should have to hit.
    static let tap: CGFloat = 44
    static let rail: CGFloat = 58, list: CGFloat = 284, listPad: CGFloat = 290
    static let bigButton: CGFloat = 48
    static let reading: CGFloat = 792, settings: CGFloat = 560, column: CGFloat = 400
    static let chatEdge: CGFloat = 16
    static let picture: CGFloat = 320, thumbnail: CGFloat = 64, scanFrame: CGFloat = 264
    static let quoteHeight: CGFloat = 104
    static let codeLines = 20, outputLines = 12, commandLines: CGFloat = 6
}

enum Motion {
    static let drawer = Animation.smooth(duration: 0.28), appear = Animation.smooth(duration: 0.28), leave = Animation.easeOut(duration: 0.18)
    static let fold = Animation.smooth(duration: 0.25), theme = Animation.easeInOut(duration: 0.2)
    static let step = Animation.smooth(duration: 0.2), tab = Animation.easeInOut(duration: 0.12)
}

// MARK: Glass

/// Apple's glass on parts that float, tinted with the theme's colour; a solid part with a line for people who turned transparency off.
private struct Glass<S: InsettableShape>: ViewModifier {
    enum Kind { case plain, search, approval, question, accent }
    let kind: Kind
    let shape: S
    let isInteractive: Bool
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var isSolid
    @Environment(\.colorSchemeContrast) private var contrast

    private var tint: Color {
        switch kind {
        case .plain: theme.bgElevated.opacity(0.7)
        case .search: theme.bgHover.opacity(0.55)
        case .approval: theme.bgElevated.mix(with: theme.warn, by: 0.12).opacity(0.84)
        case .question: theme.bgElevated.mix(with: theme.accent, by: 0.15).opacity(0.84)
        case .accent: theme.accent
        }
    }

    private var solid: Color {
        switch kind {
        case .plain: theme.bgElevated
        case .search: theme.bgHover
        case .approval: theme.bgElevated.mix(with: theme.warn, by: 0.12)
        case .question: theme.bgElevated.mix(with: theme.accent, by: 0.15)
        case .accent: theme.accent
        }
    }

    func body(content: Content) -> some View {
        if isSolid || contrast == .increased {
            content.background(solid, in: shape).overlay { if kind != .approval { shape.strokeBorder(theme.borderStrong).allowsHitTesting(false) } }
        } else {
            content.glassEffect(.regular.tint(tint).interactive(isInteractive), in: shape)
        }
    }
}

extension View {
    func glass(_ shape: some InsettableShape, isInteractive: Bool = false) -> some View { modifier(Glass(kind: .plain, shape: shape, isInteractive: isInteractive)) }
    func searchGlass() -> some View { modifier(Glass(kind: .search, shape: .rect(cornerRadius: Radius.search), isInteractive: false)) }
    func approvalGlass() -> some View { modifier(Glass(kind: .approval, shape: .rect(cornerRadius: Radius.card), isInteractive: false)) }
    func questionGlass() -> some View { modifier(Glass(kind: .question, shape: .rect(cornerRadius: Radius.card), isInteractive: false)) }
    func accentGlass() -> some View { modifier(Glass(kind: .accent, shape: .rect(cornerRadius: Radius.small), isInteractive: true)) }
}
