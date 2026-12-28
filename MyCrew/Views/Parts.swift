import CrewKit
import SwiftUI

/// One of Kiro Crew's icons. Grows with the text beside it and takes the text's colour.
struct Icon: View {
    let name: String
    @ScaledMetric private var size: CGFloat

    init(_ name: String, _ size: CGFloat = 16) {
        self.name = name
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    var body: some View { Image(name).resizable().scaledToFit().zoomFrame(width: size, height: size).accessibilityHidden(true) }
}

/// A turn per 1.2 s, or still for people who turned motion off.
struct SpinningIcon: View {
    let name: String
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill)) { context in
            Icon(name, size).rotationEffect(.degrees(isStill ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) * 300))
        }
    }
}

struct PulsingDot: View {
    let color: Color
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: isStill)) { context in
            let wave = cos(context.date.timeIntervalSinceReferenceDate / 1.6 * 2 * .pi)
            Circle().fill(color).zoomFrame(width: size, height: size).opacity(isStill ? 1 : 0.7 + 0.3 * wave)
        }
        .accessibilityHidden(true)
    }
}

// MARK: Buttons

/// Buttons in cards and at the bottom of a screen.
struct CrewButton: ButtonStyle {
    enum Kind { case main, quiet, reject, text }
    let kind: Kind
    /// Full width, at the bottom of a screen.
    var isBig = false
    var isBusy = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.theme) private var theme
    @Environment(\.isTight) private var isTight

    init(_ kind: Kind, isBig: Bool = false, isBusy: Bool = false) { (self.kind, self.isBig, self.isBusy) = (kind, isBig, isBusy) }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: isBig ? Radius.option : Radius.small)
        HStack(spacing: 6) {
            if isBusy { ProgressView().controlSize(.small).tint(color) }
            configuration.label
        }
        .style(isBig ? .bigButton : .button)
        .multilineTextAlignment(.center)
        .foregroundStyle(color)
        .zoomPadding(.horizontal, 16)
        .zoomFrame(maxWidth: isBig || isTight ? .infinity : nil, minHeight: isBig ? Size.bigButton : Size.tap)
        .background(kind == .main ? theme.accent : kind == .reject ? theme.warn.opacity(0.12) : .clear, in: shape)
        .overlay { if kind == .quiet || kind == .reject { shape.strokeBorder(kind == .quiet ? theme.border : theme.borderStrong) } }
        .opacity(!isEnabled && !isBusy ? 0.3 : configuration.isPressed ? kind == .main ? 0.85 : 0.6 : 1)
        .contentShape(shape)
    }

    private var color: Color {
        switch kind {
        case .main: theme.accentFg
        case .quiet, .reject: theme.text
        case .text: theme.accentText
        }
    }
}

/// An icon with nothing around it.
struct IconButton: ButtonStyle {
    var width: CGFloat = Size.tap
    var height: CGFloat = Size.tap
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .zoomFrame(minWidth: width, minHeight: height)
            .opacity(!isEnabled ? 0.3 : configuration.isPressed ? 0.6 : 1)
            .contentShape(.rect)
    }
}

/// The round glass buttons that float over a screen.
struct FloatingButton: View {
    let title: LocalizedStringKey
    let icon: String
    var size: CGFloat = Size.tap
    /// A dot at the icon: somebody waits. It is part of the content, as the glass covers anything laid over the button.
    var isMarked = false
    let act: () -> Void
    @Environment(\.theme) private var theme

    init(_ title: LocalizedStringKey, _ icon: String, size: CGFloat = Size.tap, isMarked: Bool = false, act: @escaping () -> Void) {
        (self.title, self.icon, self.size, self.isMarked, self.act) = (title, icon, size, isMarked, act)
    }

    var body: some View {
        Button(action: act) {
            Icon(icon, 18).foregroundStyle(theme.textStrong)
                .overlay(alignment: .topTrailing) { if isMarked { Circle().fill(theme.warn).zoomFrame(width: 8, height: 8).zoomOffset(x: 5, y: -4) } }
                .zoomFrame(minWidth: size, minHeight: size).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glass(.circle, isInteractive: true)
        .zoomFrame(minWidth: Size.tap, minHeight: Size.tap)
        .accessibilityLabel(title)
    }
}

/// The capsule with the name of the screen.
struct TitleCapsule: View {
    let title: Text
    @Environment(\.theme) private var theme

    var body: some View {
        title.style(.title).foregroundStyle(theme.textStrong).lineLimit(1)
            .zoomPadding(.horizontal, 18)
            .zoomFrame(minHeight: Size.tap)
            .glass(.rect(cornerRadius: Radius.card))
            .zoomFrame(maxWidth: 300, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("title")
    }
}

/// Rows, tiles and options answer to a finger with the theme's quiet accent.
struct RowButton: ButtonStyle {
    var radius = Radius.small
    var isSelected = false
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(isSelected || configuration.isPressed ? theme.accentSubtle : .clear, in: .rect(cornerRadius: radius))
            .contentShape(.rect(cornerRadius: radius))
            .hoverEffect(.highlight)
    }
}

/// White on one of iOS's own colours.
struct ColorTile: View {
    let icon: String
    let color: Color
    var iconSize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 30

    var body: some View {
        Icon(icon, iconSize).foregroundStyle(.white).zoomFrame(width: size, height: size).background(color, in: .rect(cornerRadius: Radius.small)).accessibilityHidden(true)
    }
}

struct SectionLabel: View {
    let title: LocalizedStringKey
    @Environment(\.theme) private var theme
    init(_ title: LocalizedStringKey) { self.title = title }
    var body: some View { Text(title).style(.section).foregroundStyle(theme.muted).accessibilityAddTraits(.isHeader) }
}

// MARK: Trouble

/// Under the title or the search field: what is wrong with the connection, and the one thing to do about it.
struct TroubleBar: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 8) {
            switch app.trouble {
            case .offline: bar("Mac not reachable", "wifi-off", theme.danger, "Retry") { app.connectLive() }
            case .domain: bar("Sign-in ended", "key-round", theme.accent, "Sign in") { app.signIn = .domain }
            case .kiroCrew: bar("Sign-in ended", "key-round", theme.accent, "Scan") { app.signIn = .kiroCrew }
            case nil: EmptyView()
            }
            if app.serverIsTooOld {
                note("Kiro Crew on your Mac needs an update", "It is older than this version of MyCrew can work with.")
            } else if !app.outdated.isEmpty {
                note("MyCrew needs an update", "Kiro Crew on your Mac has changed in a way this version of MyCrew doesn't understand yet.")
            }
        }
        .animation(Motion.appear, value: app.trouble)
    }

    static func isNeeded(_ app: AppModel) -> Bool { app.trouble != nil || app.serverIsTooOld || !app.outdated.isEmpty }

    private func bar(_ text: LocalizedStringKey, _ icon: String, _ color: Color, _ action: LocalizedStringKey, _ act: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Icon(icon, 15).foregroundStyle(color)
            Text(text).style(.card).foregroundStyle(theme.text)
            Spacer(minLength: 0)
            Button(action, action: act).buttonStyle(CrewButton(.text)).zoomPadding(.trailing, -12)
        }
        .zoomPadding(.horizontal, 12)
        .zoomFrame(minHeight: Size.tap)
        .glass(.rect(cornerRadius: Radius.signIn))
    }

    private func note(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).style(.card).foregroundStyle(theme.textStrong)
            Text(text).style(.note).foregroundStyle(theme.mutedOnGlass)
        }
        .zoomFrame(maxWidth: .infinity, alignment: .leading)
        .zoomPadding(12)
        .glass(.rect(cornerRadius: Radius.signIn))
        .accessibilityElement(children: .combine)
    }
}

/// In the middle of an empty screen or list.
struct Hint: View {
    let title: LocalizedStringKey
    var text: LocalizedStringKey?
    var action: LocalizedStringKey?
    var act: () -> Void = {}
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 4) {
            Text(title).style(text == nil ? .search : .rowTitle).foregroundStyle(text == nil ? theme.muted : theme.textStrong)
            if let text { Text(text).style(.note).foregroundStyle(theme.muted) }
            if let action { Button(action, action: act).buttonStyle(CrewButton(.quiet)).zoomPadding(.top, 8) }
        }
        .multilineTextAlignment(.center)
        .zoomPadding(.horizontal, 24)
    }
}

// MARK: Times

/// Today "9:41", then "Yesterday", the weekday, the date.
struct ShortDate: View {
    let date: Date
    var body: some View {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            Text(date, format: .dateTime.hour().minute())
        } else if calendar.isDateInYesterday(date) {
            Text("Yesterday")
        } else if date > Date().addingTimeInterval(-6 * 86400) {
            Text(date, format: .dateTime.weekday(.abbreviated))
        } else {
            Text(date, format: .dateTime.day().month(.abbreviated))
        }
    }
}

extension String {
    /// One plain line, without Markdown signs.
    var firstPlainLine: String {
        let line = split(whereSeparator: \.isNewline).lazy.map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty && !$0.hasPrefix("```") } ?? ""
        return line.withoutMarkdown
    }

    /// Code blocks as lines of code, for text that only knows inline formatting.
    var fencesAsCode: String {
        var isCode = false
        return components(separatedBy: "\n").compactMap { line in
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { isCode.toggle(); return nil }
            return isCode && !line.isEmpty && !line.contains("`") ? "`\(line)`" : line
        }.joined(separator: "\n")
    }

    /// All lines in one, as in the quote above the text field.
    var plainLines: String { split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("```") }.map(\.withoutMarkdown).joined(separator: " · ") }

    private var withoutMarkdown: String {
        let text = replacing(/^(#{1,6}|[-*>])\s+/, with: "")
        return (try? AttributedString(markdown: text)).map { String($0.characters) } ?? text
    }
}

// MARK: Buttons over scrolling text

private struct FloatingTopKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }

extension EnvironmentValues {
    fileprivate var floatingTop: CGFloat {
        get { self[FloatingTopKey.self] }
        set { self[FloatingTopKey.self] = newValue }
    }
}

/// Not `safeAreaInset`: over scrolled content iOS takes every tap in such an inset for "scroll to the top", and the buttons
/// in it are dead. So the bar only lies on top, and the content makes room for it with `belowFloatingTop`.
private struct FloatingTop<Bar: View>: ViewModifier {
    @ViewBuilder let bar: Bar
    @ViewState private var height: CGFloat = Size.tap

    func body(content: Content) -> some View {
        content.environment(\.floatingTop, height)
            .overlay(alignment: .top) { bar.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 } }
    }
}

private struct BelowFloatingTop: ViewModifier {
    @Environment(\.floatingTop) private var height
    func body(content: Content) -> some View { content.padding(.top, height) }
}

extension View {
    func floatingTop(@ViewBuilder _ bar: () -> some View) -> some View { modifier(FloatingTop(bar: bar)) }
    /// Inside the scroll view.
    func belowFloatingTop() -> some View { modifier(BelowFloatingTop()) }
}
