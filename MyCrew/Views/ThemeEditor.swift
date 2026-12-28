import CrewKit
import SwiftUI

/// A theme being made. It holds finished tokens for both modes; a change also moves the tokens that belong to it.
struct ThemeDraft: Equatable, Identifiable {
    enum Part: String, CaseIterable, Identifiable {
        case background, panels, text, quiet, lines, accent, done, needsYou, problem
        var id: String { rawValue }

        var token: String {
            switch self {
            case .background: "bg"
            case .panels: "card"
            case .text: "text"
            case .quiet: "muted"
            case .lines: "border"
            case .accent: "accent"
            case .done: "ok"
            case .needsYou: "warn"
            case .problem: "danger"
            }
        }
    }

    let id = UUID()
    var name = "", emoji = "🎨"
    /// The theme that is changed; nil makes a new one.
    var slug: String?
    var light: [String: RGBA], dark: [String: RGBA]

    init(copying table: ThemeTable) { (light, dark) = (table.light, table.dark) }

    init(changing own: OwnTheme) {
        let table = ThemeTable(own)
        (name, emoji, slug, light, dark) = (own.name, own.emoji, own.slug, table.light, table.dark)
    }

    func color(_ part: Part, isDark: Bool) -> RGBA { (isDark ? dark : light)[part.token] ?? .black }

    mutating func set(_ part: Part, _ color: RGBA, isDark: Bool) {
        if isDark { Self.set(part, color, in: &dark, isDark: true) } else { Self.set(part, color, in: &light, isDark: false) }
    }

    private static func set(_ part: Part, _ color: RGBA, in table: inout [String: RGBA], isDark: Bool) {
        let text = table["text"] ?? .black, end = isDark ? RGBA.white : .black
        switch part {
        case .background: (table["bg"], table["bgAccent"]) = (color, text.opacity(0.04).over(color))
        case .panels: (table["card"], table["bgElevated"], table["bgHover"]) = (color, color, text.opacity(0.1).over(color))
        case .text: (table["text"], table["textStrong"]) = (color, end.opacity(0.4).over(color))
        case .quiet: (table["muted"], table["mutedStrong"]) = (color, end.opacity(0.4).over(color))
        case .lines: (table["border"], table["borderStrong"]) = (color, text.opacity(0.15).over(color))
        case .accent:
            (table["accent"], table["accentSubtle"]) = (color, color.opacity(0.15))
            table["accentFg"] = RGBA.black.contrast(on: color) >= RGBA.white.contrast(on: color) ? .black : .white
        case .done: (table["ok"], table["diffAddBg"], table["diffAddText"]) = (color, color.opacity(0.15), color)
        case .needsYou: table["warn"] = color
        case .problem: (table["danger"], table["diffDelBg"], table["dangerText"]) = (color, color.opacity(0.15), color)
        }
    }

    /// Text that is hard to read on the page or on a panel gets the colour that would be readable.
    func fix(_ part: Part, isDark: Bool) -> RGBA? {
        guard part == .text || part == .quiet else { return nil }
        let table = isDark ? dark : light, now = color(part, isDark: isDark), backs = ["bg", "card"].compactMap { table[$0] }
        return now.worst(on: backs) >= 4.5 ? nil : now.readable(on: backs)
    }

    func palette(isDark: Bool) -> Palette { Palette(ThemeTable(theme)[isDark], isDark: isDark) }

    var theme: OwnTheme {
        OwnTheme(slug: slug ?? OwnTheme.madeHere + UUID().uuidString.lowercased(), name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                 emoji: emoji.isEmpty ? "🎨" : emoji, light: ThemeTable.css(light), dark: ThemeTable.css(dark))
    }
}

/// Nine colours, for light and for dark. What is saved here stays on this device.
struct ThemeEditor: View {
    let save: (OwnTheme) -> Void
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: ThemeDraft
    @ViewState private var isDark: Bool
    @ViewState private var asksToDiscard = false
    private let start: ThemeDraft

    init(_ draft: ThemeDraft, isDark: Bool, save: @escaping (OwnTheme) -> Void) {
        (self.save, start) = (save, draft)
        _draft = ViewState(initialValue: draft)
        _isDark = ViewState(initialValue: isDark)
    }

    private var canSave: Bool { !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        // The whole sheet shows the theme being made.
        let theme = draft.palette(isDark: isDark)
        ScrollView {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    field("Emoji", $draft.emoji, limit: 4, theme).multilineTextAlignment(.center).zoomFrame(width: 52)
                    field("Theme name", $draft.name, limit: 60, theme)
                }
                mode(theme)
                ThemePreview()
                VStack(spacing: 0) {
                    ForEach(ThemeDraft.Part.allCases) { part in
                        row(part, theme)
                        if part != .problem { Rectangle().fill(theme.border).zoomFrame(height: 1).accessibilityHidden(true) }
                    }
                }
                .zoomPadding(.horizontal, 14)
                .background(theme.card, in: .rect(cornerRadius: Radius.message))
                .overlay { RoundedRectangle(cornerRadius: Radius.message).strokeBorder(theme.border).allowsHitTesting(false) }
            }
            .zoomPadding(.horizontal, 16)
            .zoomPadding(.vertical, 8)
            .zoomFrame(maxWidth: Size.settings)
            .zoomFrame(maxWidth: .infinity)
            .belowFloatingTop()
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollDismissesKeyboard(.interactively)
        .floatingTop {
            HStack(spacing: 8) {
                FloatingButton("Close", "x") { if draft == start { dismiss() } else { asksToDiscard = true } }
                TitleCapsule(title: Text("Your colours"))
                Spacer(minLength: 0)
                Button {
                    save(draft.theme)
                    dismiss()
                } label: { Text("Save").style(.title).foregroundStyle(theme.accentFg).zoomPadding(.horizontal, 18).zoomFrame(minHeight: Size.tap).background(theme.accent, in: .capsule) }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.3)
            }
            .zoomPadding(.horizontal, 12)
            .zoomPadding(.top, 12)
        }
        .background(theme.bg.ignoresSafeArea())
        .themed(theme)
        .environment(\.colorScheme, isDark ? .dark : .light)
        .interactiveDismissDisabled(draft != start)
        .confirmationDialog("Discard changes?", isPresented: $asksToDiscard, titleVisibility: .visible) { Button("Discard", role: .destructive) { dismiss() } }
    }

    private func field(_ title: LocalizedStringKey, _ text: Binding<String>, limit: Int, _ theme: Palette) -> some View {
        TextField(text: text, prompt: Text(title).foregroundStyle(theme.muted)) { Text(title) }
            .style(.body)
            .foregroundStyle(theme.text)
            .onChange(of: text.wrappedValue) { if text.wrappedValue.count > limit { text.wrappedValue = String(text.wrappedValue.prefix(limit)) } }
            .zoomPadding(.horizontal, 12)
            .zoomFrame(minHeight: Size.tap)
            .background(theme.card, in: .rect(cornerRadius: Radius.option))
            .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(theme.border).allowsHitTesting(false) }
    }

    private func mode(_ theme: Palette) -> some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { dark in
                Button { isDark = dark } label: {
                    HStack(spacing: 6) { Icon(dark ? "moon" : "sun", 14); Text(dark ? "Dark" : "Light").style(.segment) }
                        .foregroundStyle(isDark == dark ? theme.textStrong : theme.text)
                        .zoomFrame(maxWidth: .infinity, minHeight: 34)
                        .overlay { if isDark == dark { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(theme.accent, lineWidth: 1.5) } }
                }
                .buttonStyle(RowButton(isSelected: isDark == dark))
                .accessibilityAddTraits(isDark == dark ? .isSelected : [])
            }
        }
        .zoomPadding(3)
        .background(theme.card, in: .rect(cornerRadius: Radius.option))
        .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(theme.border).allowsHitTesting(false) }
    }

    private func row(_ part: ThemeDraft.Part, _ theme: Palette) -> some View {
        let color = draft.color(part, isDark: isDark), fix = draft.fix(part, isDark: isDark), (title, note) = words(part)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).style(.setting).foregroundStyle(theme.text)
                if let fix {
                    HStack(spacing: 0) {
                        Text("Hard to read").style(.note).foregroundStyle(theme.warnText)
                        Button("Fix") { draft.set(part, fix, isDark: isDark) }.buttonStyle(CrewButton(.text))
                    }
                } else if let note { Text(note).style(.note).foregroundStyle(theme.muted) }
            }
            Spacer(minLength: 0)
            Text(verbatim: color.css).style(.code).foregroundStyle(theme.muted).accessibilityHidden(true)
            ColorPicker(selection: Binding { color.color } set: { draft.set(part, RGBA($0), isDark: isDark) }, supportsOpacity: false) { Text(title) }.labelsHidden()
        }
        .zoomFrame(minHeight: 48)
    }

    private func words(_ part: ThemeDraft.Part) -> (LocalizedStringKey, LocalizedStringKey?) {
        switch part {
        case .background: ("Background", "Behind everything")
        case .panels: ("Panels", "Lists, cards, composer")
        case .text: ("Text", nil)
        case .quiet: ("Quiet text", "Times, second lines")
        case .lines: ("Lines", nil)
        case .accent: ("Accent", "Buttons, links, selection")
        case .done: ("Done", nil)
        case .needsYou: ("Needs you", nil)
        case .problem: ("Problem", nil)
        }
    }
}
