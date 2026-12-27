import CrewKit
import SwiftUI

/// Everything changes at once when tapped. What is picked here is for this device only.
struct ThemePage: View {
    let back: () -> Void
    @EnvironmentObject private var themes: ThemeModel
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.horizontalSizeClass) private var width
    @ViewState private var edited: ThemeDraft?
    @ViewState private var deleted: OwnTheme?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                follow
                ThemePreview().padding(.top, 8)
                SectionLabel("Mode").padding(EdgeInsets(top: 18, leading: 4, bottom: 6, trailing: 4))
                modes
                if themes.mode == .scheduled { times.padding(.top, 4) }
                SectionLabel("Theme").padding(EdgeInsets(top: 18, leading: 4, bottom: 6, trailing: 4))
                grid(ThemeTable.builtIn)
                if !themes.own.isEmpty {
                    SectionLabel("Your themes").padding(EdgeInsets(top: 18, leading: 4, bottom: 6, trailing: 4))
                    grid(themes.own)
                }
                Button { edited = ThemeDraft(copying: themes.table(themes.themeID) ?? ThemeTable.builtIn[0]) } label: {
                    HStack(spacing: 6) { Icon("palette", 16); Text("Make your own colours") }.frame(maxWidth: .infinity)
                }
                .buttonStyle(CrewButton(.quiet))
                .padding(.top, 12)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: Size.settings)
            .frame(maxWidth: .infinity)
            .belowFloatingTop()
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .floatingTop {
            HStack(spacing: 8) {
                FloatingButton("Back", "chevron-left", act: back)
                TitleCapsule(title: Text("Theme"))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
        }
        .background(theme.bg.ignoresSafeArea())
        .accessibilityAction(.escape, back)
        .sheet(item: $edited) { draft in ThemeEditor(draft, isDark: theme.isDark) { themes.save($0) } }
        .confirmationDialog("Delete this theme?", isPresented: Binding { deleted != nil } set: { if !$0 { deleted = nil } }, titleVisibility: .visible, presenting: deleted) { own in
            Button("Delete", role: .destructive) { themes.delete(own) }
        } message: { Text(verbatim: $0.name) }
    }

    private var follow: some View {
        Toggle(isOn: $themes.followsMac) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Same as Kiro Crew").style(.setting).foregroundStyle(theme.text)
                Text(themes.followsMac ? "Follows the theme on your Mac." : "Off, because you picked a theme here.").style(.note).foregroundStyle(theme.muted)
            }
        }
        .tint(theme.accent)
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    private var modes: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: size.isAccessibilitySize ? 2 : 4)
        return LazyVGrid(columns: columns, spacing: 0) {
            ForEach(ThemeModel.Mode.allCases) { mode in
                let isOn = themes.mode == mode
                Button { themes.choose(mode) } label: {
                    HStack(spacing: 6) {
                        Icon(mode.icon, 14)
                        Text(mode.label).style(.segment).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(isOn ? theme.textStrong : theme.text)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .overlay { if isOn { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(theme.accent, lineWidth: 1.5) } }
                    .padding(.vertical, 5)
                }
                .buttonStyle(ModeButton(isSelected: isOn))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, -2)
        .background(theme.card, in: .rect(cornerRadius: Radius.option))
        .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(theme.border).allowsHitTesting(false) }
    }

    private struct ModeButton: ButtonStyle {
        let isSelected: Bool
        @Environment(\.theme) private var theme
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background { RoundedRectangle(cornerRadius: Radius.small).fill(isSelected || configuration.isPressed ? theme.accentSubtle : .clear).padding(.vertical, 5) }
                .contentShape(.rect)
        }
    }

    private var times: some View {
        VStack(spacing: 0) {
            time("Light from", themes.lightFrom) { themes.choose(lightFrom: $0) }
            time("Dark from", themes.darkFrom) { themes.choose(darkFrom: $0) }
        }
        .padding(.horizontal, 4)
    }

    private func time(_ title: LocalizedStringKey, _ minutes: Int, _ set: @escaping (Int) -> Void) -> some View {
        let day = Calendar.current.startOfDay(for: Date())
        return DatePicker(selection: Binding {
            Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            set((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        }, displayedComponents: .hourAndMinute) { Text(title).style(.setting).foregroundStyle(theme.text) }
            .frame(minHeight: 50)
    }

    private func grid(_ tables: [ThemeTable]) -> some View {
        let count = size.isAccessibilitySize ? 2 : width == .regular ? 5 : 3
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: count), spacing: 8) {
            ForEach(tables) { table in
                let isOn = themes.themeID == table.id
                Button { themes.choose(theme: table.id) } label: { tile(table, isOn: isOn) }
                    .buttonStyle(RowButton(radius: Radius.option))
                    .accessibilityLabel(table.label)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .contextMenu {
                        if let own = themes.made(table.id) {
                            Button("Edit", image: .pencil) { edited = ThemeDraft(changing: own) }
                            Button("Delete", image: .trash2, role: .destructive) { deleted = own }
                        }
                    }
            }
        }
    }

    private func tile(_ table: ThemeTable, isOn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ThemePicture(theme: Palette(theme.isDark ? table.dark : table.light, isDark: theme.isDark))
            HStack(spacing: 6) {
                Text(verbatim: table.emoji)
                table.label.lineLimit(1).minimumScaleFactor(0.75)
            }
            .style(.tile)
            .foregroundStyle(isOn ? theme.textStrong : theme.text)
            .padding(.horizontal, 4)
            .padding(.bottom, 3)
        }
        .padding(4)
        .background(isOn ? theme.accentSubtle : theme.card, in: .rect(cornerRadius: Radius.option))
        .overlay { RoundedRectangle(cornerRadius: Radius.option).strokeBorder(isOn ? theme.accent : theme.border, lineWidth: isOn ? 2 : 1) }
    }
}

/// The most important pieces in the current theme.
struct ThemePreview: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                ThinkingRow()
                InlineText(line: String(localized: "The cards have **more room** now."), style: .quote, look: TextLook(theme))
                Text(verbatim: "+ padding: 24px;").style(.code).foregroundStyle(theme.diffAddText).padding(.horizontal, 8).padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.diffAddBg, in: .rect(cornerRadius: Radius.small))
            }
            VStack(spacing: 10) {
                Text("Looks good!").style(.body).foregroundStyle(theme.text).padding(.horizontal, 16).padding(.vertical, 8)
                    .background(theme.card, in: .rect(cornerRadius: Radius.message))
                    .overlay { RoundedRectangle(cornerRadius: Radius.message).strokeBorder(theme.border) }
                HStack(spacing: 6) { Icon("plus", 15); Text("New").style(.new) }.foregroundStyle(theme.accentFg)
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .background(theme.accent, in: .rect(cornerRadius: Radius.small))
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(12)
        .overlay { RoundedRectangle(cornerRadius: Radius.message).strokeBorder(theme.border) }
        .accessibilityHidden(true)
    }
}

/// A small chat in a theme's own colours.
private struct ThemePicture: View {
    let theme: Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Capsule().fill(theme.card).overlay { Capsule().strokeBorder(theme.border) }.frame(width: 40, height: 11).frame(maxWidth: .infinity, alignment: .trailing)
            Capsule().fill(theme.text).frame(width: 66, height: 4)
            Capsule().fill(theme.muted).frame(width: 47, height: 4)
            HStack(spacing: 4) {
                Capsule().fill(theme.accent).frame(width: 24, height: 7)
                Circle().fill(theme.ok).frame(width: 7, height: 7)
                Circle().fill(theme.warn).frame(width: 7, height: 7)
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52)
        .background(theme.bg, in: .rect(cornerRadius: Radius.small))
    }
}
