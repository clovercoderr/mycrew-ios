import CrewKit
import SwiftUI

/// A colour with numbers, for the rule that keeps text readable.
struct RGBA: Equatable {
    var red: Double, green: Double, blue: Double, alpha = 1.0

    static let black = RGBA(red: 0, green: 0, blue: 0), white = RGBA(red: 255, green: 255, blue: 255)

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) { (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha) }

    /// `#rgb`, `#rrggbb`, `#rrggbbaa`, `rgb(…)` or `rgba(…)`; nil for anything else a style sheet may hold.
    init?(_ css: String) {
        let text = css.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") {
            var hex = String(text.dropFirst())
            if hex.count == 3 || hex.count == 4 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count == 6 || hex.count == 8, let value = UInt32(hex.count == 6 ? hex + "FF" : hex, radix: 16) else { return nil }
            self.init(red: Double(value >> 24), green: Double(value >> 16 & 255), blue: Double(value >> 8 & 255), alpha: Double(value & 255) / 255)
        } else if let match = text.wholeMatch(of: /rgba?\((.+)\)/) {
            let parts = match.output.1.split { ", /".contains($0) }.map { part in
                part.hasSuffix("%") ? Double(part.dropLast()).map { $0 / 100 } : Double(part)
            }
            guard parts.count >= 3, let red = parts[0], let green = parts[1], let blue = parts[2] else { return nil }
            self.init(red: red, green: green, blue: blue, alpha: parts.count > 3 ? parts[3] ?? 1 : 1)
        } else { return nil }
    }

    init(_ color: Color) {
        let parts = color.resolve(in: EnvironmentValues())
        func byte(_ part: Float) -> Double { Double(min(max(part, 0), 1) * 255).rounded() }
        self.init(red: byte(parts.red), green: byte(parts.green), blue: byte(parts.blue), alpha: Double(parts.opacity))
    }

    /// `#rrggbb`, with the alpha behind it when there is one.
    var css: String {
        ([red, green, blue] + (alpha < 1 ? [alpha * 255] : [])).reduce("#") { $0 + String(format: "%02x", Int($1.rounded())) }
    }

    var color: Color { Color(.sRGB, red: red / 255, green: green / 255, blue: blue / 255, opacity: alpha) }
    func opacity(_ alpha: Double) -> RGBA { RGBA(red: red, green: green, blue: blue, alpha: alpha) }

    func over(_ back: RGBA) -> RGBA {
        func mix(_ a: Double, _ b: Double) -> Double { a * alpha + b * (1 - alpha) }
        return RGBA(red: mix(red, back.red), green: mix(green, back.green), blue: mix(blue, back.blue))
    }

    private var luminance: Double {
        let parts = [red, green, blue].map { value in
            let value = value / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    func contrast(on back: RGBA) -> Double {
        let (a, b) = (luminance, back.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
    func worst(on backs: [RGBA]) -> Double { backs.map(contrast).min() ?? 21 }

    /// The rule: towards black or white, 2% at a time, until it reads on every background.
    func readable(on backs: [RGBA]) -> RGBA {
        if worst(on: backs) >= 4.5 { return self }
        let end = RGBA.black.worst(on: backs) >= RGBA.white.worst(on: backs) ? RGBA.black : .white
        for step in 1...50 {
            let mixed = end.opacity(Double(step) / 50).over(self)
            if mixed.worst(on: backs) >= 4.5 { return mixed }
        }
        return end
    }
}

/// One theme with finished colours for both modes, by token name.
struct ThemeTable: Identifiable {
    let id: String
    let name: String
    let emoji: String
    let light: [String: RGBA], dark: [String: RGBA]

    /// All built-in themes, in Kiro Crew's order, from its own style sheets.
    static let builtIn: [ThemeTable] = {
        struct File: Decodable {
            struct Theme: Decodable { let slug: String, name: String, emoji: String, light: [String: String], dark: [String: String] }
            let themes: [Theme]
        }
        guard let url = Bundle.main.url(forResource: "themes", withExtension: "json"), let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.themes.map { theme in
            ThemeTable(id: theme.slug, name: theme.name, emoji: theme.emoji, light: theme.light.compactMapValues(RGBA.init), dark: theme.dark.compactMapValues(RGBA.init))
        }
    }()

    static func builtIn(_ id: String) -> ThemeTable? { builtIn.first { $0.id == id } }

    var label: Text {
        switch id {
        case "highcontrast": Text("High Contrast")
        case "colorblind": Text("Color-blind safe")
        default: Text(verbatim: name)
        }
    }
}

extension ThemeTable {
    /// A theme somebody made or installed. What it leaves out comes from Emerald; text that is hard to read is corrected.
    init(_ own: OwnTheme) {
        let base = Self.builtIn("emerald")
        self.init(id: own.id, name: own.name, emoji: own.emoji,
                  light: Self.table(own.light, base: base?.light ?? [:], isLight: true), dark: Self.table(own.dark, base: base?.dark ?? [:], isLight: false))
    }

    private static let variables = [
        "bg": "bg", "bgAccent": "bg-accent", "bgElevated": "bg-elevated", "bgHover": "bg-hover", "card": "card", "text": "text",
        "textStrong": "text-strong", "muted": "muted", "mutedStrong": "muted-strong", "border": "border", "borderStrong": "border-strong",
        "accent": "accent", "accentFg": "accent-fg", "accentSubtle": "accent-subtle", "ok": "ok", "warn": "warn", "danger": "danger",
        "infoText": "info", "codeKey": "json-key", "diffAddBg": "diff-add", "diffDelBg": "diff-del", "diffAddText": "diff-add-text", "dangerText": "diff-del-text",
    ]

    static func css(_ table: [String: RGBA]) -> [String: String] {
        var css: [String: String] = [:]
        for (token, name) in variables { if let color = table[token] { css["--" + name] = color.css } }
        return css
    }

    subscript(isDark: Bool) -> [String: RGBA] { isDark ? dark : light }

    /// The same steps that made `Resources/themes.json`, with the same backgrounds for every text.
    static func table(_ css: [String: String], base: [String: RGBA], isLight: Bool) -> [String: RGBA] {
        var table = base
        for (token, name) in variables {
            if let value = css["--" + name] ?? css[name], let color = RGBA(value) { table[token] = color }
        }
        func raw(_ token: String) -> RGBA { table[token] ?? .black }
        let bg = raw("bg"), accent = raw("accent"), warn = raw("warn")
        let elevated = raw("bgElevated").over(bg), hover = raw("bgHover").over(bg), card = raw("card").over(bg), bar = raw("bgAccent").over(bg)
        let selected = raw("accentSubtle").over(elevated), selectedOnPage = raw("accentSubtle").over(bg)
        let approval = warn.opacity(0.12).over(elevated), question = accent.opacity(0.15).over(elevated)
        let badge = raw("accentSubtle").over(question), pill = warn.opacity(0.22).over(approval), reject = warn.opacity(0.12).over(approval)
        let glass = [bg, accent.opacity(0.6).over(bg), raw("text").opacity(0.35).over(bg)].map { elevated.opacity(0.72).over($0) }
        let texts: [(String, RGBA, [RGBA])] = [
            ("mutedOnSelected", raw("muted"), [selected]),
            ("mutedOnGlass", raw("muted"), glass),
            ("accentText", accent, [bg, elevated, hover, selected, card, selectedOnPage]),
            ("badgeText", accent, [badge, selected]),
            ("okText", raw("ok"), [card, elevated]),
            ("warnText", warn, [elevated, selected]),
            ("pillText", isLight ? RGBA.black.opacity(0.5).over(warn) : warn, [pill]),
            ("text", raw("text"), [bg, card, elevated, hover, selected, approval, question, reject]),
            ("textStrong", raw("textStrong"), [bg, card, elevated, hover, selected]),
            ("muted", raw("muted"), [bg, elevated, bar, hover, card]),
            ("accentFg", raw("accentFg"), [accent]),
            ("infoText", raw("infoText"), [elevated, selected]),
            ("codeKey", raw("codeKey"), [elevated]),
            ("dangerText", raw("dangerText"), [raw("diffDelBg").over(bg), elevated, bg]),
            ("diffAddText", raw("diffAddText"), [raw("diffAddBg").over(bg), elevated]),
        ]
        for (token, color, backs) in texts { table[token] = color.readable(on: backs) }
        table["pillBg"] = warn.opacity(0.22)
        return table
    }
}

/// Which theme is on: the Mac's, or one chosen here. Nothing chosen here is ever sent to the Mac.
@MainActor
final class ThemeModel: ObservableObject {
    enum Mode: String, CaseIterable, Codable, Identifiable {
        case auto, light, dark, scheduled
        var id: String { rawValue }
        var label: LocalizedStringKey {
            switch self {
            case .auto: "Auto"
            case .light: "Light"
            case .dark: "Dark"
            case .scheduled: "Scheduled"
            }
        }
        var icon: String {
            switch self {
            case .auto: "monitor"
            case .light: "sun"
            case .dark: "moon"
            case .scheduled: "clock"
            }
        }
    }

    private struct Saved: Codable {
        var followsMac = true
        var mode = Mode.auto
        var theme = "dracula"
        var lightFrom = 7 * 60, darkFrom = 19 * 60
        /// What the Mac said last, for the next start.
        var mac: Look?
        var own: [OwnTheme] = []
        /// Made on this device, and only here.
        var made: [OwnTheme]?
    }

    @Published private var saved: Saved { didSet { Preference.save(saved, Preference.theme) } }
    /// Goes up when the time says it is light or dark now.
    @Published private var clock = Date()
    private var waiting: Task<Void, Never>?

    init() {
        saved = Preference.load(Saved.self, Preference.theme) ?? Saved()
        wait()
    }

    var followsMac: Bool {
        get { saved.followsMac }
        set {
            // Turning it off keeps what is on screen.
            let now = (mode, themeID, lightFrom, darkFrom)
            saved.followsMac = newValue
            if !newValue { (saved.mode, saved.theme, saved.lightFrom, saved.darkFrom) = now }
            wait()
        }
    }

    var mode: Mode {
        guard saved.followsMac, let mac = saved.mac else { return saved.followsMac ? .auto : saved.mode }
        return switch mac.mode {
        case "light": .light
        case "dark": .dark
        case "schedule": .scheduled
        default: .auto
        }
    }

    /// A theme this version does not know, and that brings no colours, leaves the last one on.
    var themeID: String {
        if saved.followsMac, let color = saved.mac?.color, table(color) != nil { return color }
        return table(saved.theme) == nil ? "dracula" : saved.theme
    }

    var lightFrom: Int { saved.followsMac ? Self.minutes(saved.mac?.lightFrom) ?? saved.lightFrom : saved.lightFrom }
    var darkFrom: Int { saved.followsMac ? Self.minutes(saved.mac?.darkFrom) ?? saved.darkFrom : saved.darkFrom }
    private var all: [OwnTheme] { (saved.made ?? []) + saved.own }
    var own: [ThemeTable] { all.map(ThemeTable.init) }

    /// A theme that was made here and may be changed.
    func made(_ id: String) -> OwnTheme? { saved.made?.first { $0.id == id } }

    func save(_ theme: OwnTheme) {
        var made = saved.made ?? []
        if let index = made.firstIndex(where: { $0.id == theme.id }) { made[index] = theme } else { made.append(theme) }
        saved.made = made
        choose(theme: theme.id)
    }

    func delete(_ theme: OwnTheme) { saved.made?.removeAll { $0.id == theme.id } }

    func table(_ id: String) -> ThemeTable? { ThemeTable.builtIn(id) ?? all.first { $0.id == id }.map(ThemeTable.init) }

    func choose(_ mode: Mode) { change { $0.mode = mode } }
    func choose(theme: String) { change { $0.theme = theme } }
    func choose(lightFrom: Int) { change { $0.lightFrom = lightFrom } }
    func choose(darkFrom: Int) { change { $0.darkFrom = darkFrom } }

    private func change(_ edit: (inout Saved) -> Void) {
        followsMac = false
        edit(&saved)
        wait()
    }

    func macSaid(_ look: Look, own: [OwnTheme]?) {
        var new = saved
        new.mac = look
        if let own { new.own = own }
        // Keep the Mac's last known theme as the one to fall back to.
        if new.followsMac, ThemeTable.builtIn(look.color) != nil || new.own.contains(where: { $0.id == look.color }) { new.theme = look.color }
        saved = new
        wait()
    }

    func forgetMac() { (saved.mac, saved.own) = (nil, []) }

    /// nil follows the device.
    var scheme: ColorScheme? {
        switch mode {
        case .auto: nil
        case .light: .light
        case .dark: .dark
        case .scheduled: Self.isLight(at: Self.minute(of: clock), from: lightFrom, until: darkFrom) ? .light : .dark
        }
    }

    func palette(_ scheme: ColorScheme, highContrast: Bool) -> Palette {
        let table = highContrast ? ThemeTable.builtIn("highcontrast") : table(themeID)
        return Palette(scheme == .dark ? table?.dark ?? [:] : table?.light ?? [:], isDark: scheme == .dark)
    }

    nonisolated static func isLight(at now: Int, from light: Int, until dark: Int) -> Bool {
        light <= dark ? (light..<dark).contains(now) : !(dark..<light).contains(now)
    }

    nonisolated static func minutes(_ text: String?) -> Int? {
        guard let parts = text?.split(separator: ":").compactMap({ Int($0) }), parts.count >= 2, 0..<24 ~= parts[0], 0..<60 ~= parts[1] else { return nil }
        return parts[0] * 60 + parts[1]
    }

    private static func minute(of date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// Also called when the app comes to the front.
    func wait() {
        waiting?.cancel()
        guard mode == .scheduled else { return }
        clock = Date()
        waiting = Task { [weak self] in
            while !Task.isCancelled {
                let now = Date()
                let next = Calendar.current.nextDate(after: now, matching: DateComponents(second: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(60)
                try? await Task.sleep(for: .seconds(next.timeIntervalSince(now)))
                guard let self, !Task.isCancelled else { return }
                let before = scheme
                let date = Date()
                if Self.isLight(at: Self.minute(of: date), from: lightFrom, until: darkFrom) != (before == .light) { clock = date }
            }
        }
    }
}
