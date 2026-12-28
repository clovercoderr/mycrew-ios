import XCTest
@testable import CrewKit
@testable import MyCrew

/// Colours, times, quotes and file changes: everything the screens calculate themselves.
@MainActor
final class LookTests: XCTestCase {
    /// The panel takes 40 % between its limits, but the chat keeps its room.
    func testPanelWidth() {
        XCTAssertEqual(PanelSize.width(nil, in: 1194), 460)
        XCTAssertEqual(PanelSize.width(nil, in: 830), 320)
        XCTAssertEqual(PanelSize.width(nil, in: 1000), 400)
        XCTAssertEqual(PanelSize.width(900, in: 1194), 1194 - 16 - 480)
        XCTAssertEqual(PanelSize.width(200, in: 1194), 320)
        XCTAssertTrue(PanelSize.fits(in: 816))
        XCTAssertFalse(PanelSize.fits(in: 815))
    }

    /// Every text token with the backgrounds it stands on, in every theme and mode.
    func testBuiltInThemesAreCompleteAndReadable() throws {
        XCTAssertEqual(ThemeTable.builtIn.count, 21)
        for theme in ThemeTable.builtIn {
            for table in [theme.light, theme.dark] {
                let bg = try XCTUnwrap(table["bg"], theme.id)
                for (text, back) in [("text", "bg"), ("text", "card"), ("muted", "bgElevated"), ("accentText", "bg"), ("accentFg", "accent"), ("text", "bgHover")] {
                    let ratio = try XCTUnwrap(table[text]).contrast(on: try XCTUnwrap(table[back]).over(bg))
                    XCTAssertGreaterThanOrEqual(ratio, 4.49, "\(theme.id): \(text) on \(back)")
                }
                XCTAssertEqual(Set(table.keys), Set(ThemeTable.builtIn[0].light.keys), theme.id)
            }
        }
    }

    /// `tools/ghosts.mjs` wrote these faces with the generator Kiro Crew ships.
    func testBotsHaveTheSameFacesAsOnTheMac() throws {
        let url = try XCTUnwrap(Bundle(for: LookTests.self).url(forResource: "faces", withExtension: "json"))
        let faces = try JSONDecoder().decode([String: Bot.Ghost].self, from: Data(contentsOf: url))
        XCTAssertGreaterThan(faces.count, 200)
        for (name, face) in faces { XCTAssertEqual(Bot.Ghost.drawn(for: name), face, name) }
        for face in faces.values {
            for part in ["eyes-\(face.eyes)", "brows-\(face.brows)", "mouth-\(face.mouth)", "accessory-\(face.accessory)", "prop-\(face.prop)"] where !part.hasSuffix("-none") {
                XCTAssertNotNil(UIImage(named: "face-\(part)"), part)
            }
        }
    }

    func testFixedFacesPosesAndPictures() throws {
        func bot(_ avatar: String) throws -> Bot { try XCTUnwrap(Bot(XCTUnwrap(JSON(text: #"{"slug":"a","name":"a","avatar":"# + avatar + "}")))) }
        XCTAssertNil(try bot("{}").face)
        XCTAssertNil(try bot(#"{"kind":"pack","id":"x"}"#).face)
        XCTAssertEqual(try bot(##"{"kind":"icon","pose":"pose-3","bg":"#21a5de"}"##).face, .pose("pose-3", color: "#21a5de"))
        XCTAssertEqual(try bot(#"{"kind":"image","v":4,"file":"x.png"}"#).face, .picture(version: 4))
        let ghost = Bot.Ghost(eyes: "heart", brows: "none", mouth: "cat", accessory: "crown", prop: "none", blush: true, flip: false, tile: "#21de21")
        XCTAssertEqual(try bot(##"{"kind":"ghost","traits":{"eyes":"heart","brows":"none","mouth":"cat","accessory":"crown","prop":"none","blush":true,"flip":false,"tile":"#21de21"}}"##).face, .ghost(ghost))
    }

    func testColoursMadeHere() throws {
        var draft = ThemeDraft(copying: try XCTUnwrap(ThemeTable.builtIn("dracula")))
        draft.name = "  Garden "
        draft.set(.accent, RGBA(red: 0, green: 90, blue: 60), isDark: false)
        XCTAssertEqual(draft.light["accentFg"], .white, "what reads better on the accent")
        XCTAssertEqual(draft.dark["accent"], ThemeTable.builtIn("dracula")?.dark["accent"], "the other mode stays")
        draft.set(.background, .white, isDark: false)
        draft.set(.panels, .white, isDark: false)
        draft.set(.quiet, RGBA(red: 200, green: 200, blue: 200), isDark: false)
        let fixed = try XCTUnwrap(draft.fix(.quiet, isDark: false))
        XCTAssertGreaterThanOrEqual(fixed.contrast(on: .white), 4.5)
        draft.set(.quiet, fixed, isDark: false)
        XCTAssertNil(draft.fix(.quiet, isDark: false))

        let themes = ThemeModel(), theme = draft.theme
        themes.save(theme)
        XCTAssertEqual(theme.name, "Garden")
        XCTAssertEqual(themes.themeID, theme.id)
        XCTAssertFalse(themes.followsMac)
        XCTAssertEqual(ThemeModel().table(theme.id)?.light["accent"], RGBA("#005a3c"), "still there after a new start")
        themes.macSaid(Look(try XCTUnwrap(JSON(text: #"{"mode":"dark","color":"nord"}"#))), own: [])
        XCTAssertNotNil(themes.made(theme.id), "the Mac's answer does not remove it")
        themes.delete(theme)
        XCTAssertEqual(themes.themeID, "dracula")
        themes.followsMac = true
    }

    func testColourText() {
        XCTAssertEqual(RGBA("#ABCDEF")?.css, "#abcdef")
        XCTAssertEqual(RGBA("#11223380").flatMap { RGBA($0.css) }?.css, "#11223380")
        XCTAssertEqual(RGBA(RGBA(red: 12, green: 200, blue: 99).color).css, "#0cc863")
    }

    func testCodeInQuotes() {
        XCTAssertEqual("Ready.\n```html\n<h1>Hi</h1>\n```\nBye".fencesAsCode, "Ready.\n`<h1>Hi</h1>`\nBye")
    }

    func testOwnThemeIsFilledUpAndCorrected() throws {
        let own = try XCTUnwrap(OwnTheme(JSON(text: ##"{"slug":"beach","name":"Beach","dark":{"--bg":"#102a33","--muted":"#2f5d6b","--accent":"rgb(255, 179, 71)"},"light":{}}"##), emoji: "🏖️"))
        let theme = ThemeTable(own)
        XCTAssertEqual(theme.id, "custom-beach")
        XCTAssertEqual(theme.dark["bg"], RGBA("#102A33"))
        XCTAssertEqual(theme.dark["accent"], RGBA("#FFB347"))
        XCTAssertEqual(Set(theme.dark.keys), Set(ThemeTable.builtIn[0].dark.keys), "nothing is missing")
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(theme.dark["muted"]).contrast(on: try XCTUnwrap(theme.dark["bg"])), 4.5)
        XCTAssertNotEqual(theme.dark["muted"], RGBA("#2F5D6B"))
    }

    func testColourSpellings() {
        XCTAssertEqual(RGBA("#abc"), RGBA("#AABBCC"))
        XCTAssertEqual(RGBA("#00000080")?.alpha ?? 0, 0.5, accuracy: 0.01)
        XCTAssertEqual(RGBA("rgba(1, 2, 3, 0.5)"), RGBA(red: 1, green: 2, blue: 3, alpha: 0.5))
        XCTAssertNil(RGBA("var(--x)"))
        XCTAssertNil(RGBA("#12"))
    }

    func testSchedule() {
        XCTAssertEqual(ThemeModel.minutes("07:30"), 450)
        XCTAssertNil(ThemeModel.minutes("25:00"))
        XCTAssertNil(ThemeModel.minutes(""))
        XCTAssertTrue(ThemeModel.isLight(at: 420, from: 420, until: 1140))
        XCTAssertFalse(ThemeModel.isLight(at: 1140, from: 420, until: 1140))
        XCTAssertTrue(ThemeModel.isLight(at: 10, from: 1200, until: 300), "light through the night")
    }

    func testFollowsTheMacUntilSomethingIsPicked() {
        UserDefaults.standard.removeObject(forKey: Preference.theme)
        defer { UserDefaults.standard.removeObject(forKey: Preference.theme) }
        let themes = ThemeModel()
        XCTAssertEqual(themes.themeID, "dracula")
        themes.macSaid(Look(JSON(text: #"{"mode":"dark","color":"nord"}"#)), own: [])
        XCTAssertEqual(themes.themeID, "nord")
        XCTAssertEqual(themes.scheme, .dark)
        themes.macSaid(Look(JSON(text: #"{"mode":"dark","color":"from-the-future"}"#)), own: [])
        XCTAssertEqual(themes.themeID, "nord", "an unknown theme changes nothing")
        themes.choose(theme: "kiro")
        XCTAssertFalse(themes.followsMac)
        XCTAssertEqual(themes.scheme, .dark, "the mode on screen stays")
        XCTAssertEqual(ThemeModel().themeID, "kiro", "kept for the next start")
        themes.followsMac = true
        XCTAssertEqual(themes.themeID, "kiro", "until the Mac is asked again")
    }

    func testQuoteThereAndBack() throws {
        let reply = try XCTUnwrap(ChatMessage(JSON(text: #"{"role":"assistant","content":"One\nTwo","ts":"2026-01-02T03:04:05Z","meta":{"mid":"m-1"}}"#)))
        let quote = Quote(reply, author: "Kiro Crew")
        XCTAssertEqual(quote.block, "> One\n> Two\n> — quoting an earlier message from the assistant")
        let row = JSON.object(["role": .string("user"), "content": .string(quote.block + "\n\nYes"), "meta": .object(["mid": .string("m-2"), "quote": quote.json])])
        let sent = try XCTUnwrap(ChatMessage(row))
        XCTAssertEqual(sent.text, "Yes")
        XCTAssertEqual(sent.quote, quote)
        // Without the block the text stays as it is and there is no card.
        let other = try XCTUnwrap(ChatMessage(JSON.object(["role": .string("user"), "content": .string("Yes"), "meta": .object(["quote": quote.json])])))
        XCTAssertNil(other.quote)
        XCTAssertEqual(other.text, "Yes")
    }

    func testLongQuoteIsCutAtASpace() {
        let cut = Quote.shorten(String(repeating: "word ", count: 400))
        XCTAssertLessThanOrEqual(cut.count, 1501)
        XCTAssertTrue(cut.hasSuffix("word…"))
        XCTAssertEqual(Quote.shorten(String(repeating: "x", count: 1600)).count, 1501)
    }

    func testFileChange() throws {
        let change = try XCTUnwrap(FileChange(JSON(text: #"{"path":"/a/b.css","before":"a\nb\nc\nd\ne\nf\ng","after":"a\nb\nc\nX\nY\ne\nf\ng"}"#)))
        XCTAssertEqual(change.name, "b.css")
        XCTAssertEqual([change.removed, change.added], [1, 2])
        XCTAssertEqual(change.lines.map(\.text), ["b", "c", "d", "X", "Y", "e", "f"], "two lines around")
        XCTAssertEqual(change.lines.map(\.number), [2, 3, 4, 4, 5, 6, 7])
    }

    func testPlainLines() {
        XCTAssertEqual("**Bold** text\n\n- one\n```\ncode".plainLines, "Bold text · one · code")
        XCTAssertEqual("# Title\nmore".firstPlainLine, "Title")
    }

    func testSizesStayInTheirLimitsAndOldChoicesCarryOver() throws {
        XCTAssertEqual([10, 85.4, 117.6, 400].map(ChatScale.limited), [85, 85, 118, 200])
        let store = try XCTUnwrap(UserDefaults(suiteName: "sizes"))
        for (old, new) in [(-1, 90), (0, nil), (2, 125), (4, 165)] as [(Int, Int?)] {
            store.removePersistentDomain(forName: "sizes")
            store.set(old, forKey: "chatTextSize")
            ChatScale.takeOver(store)
            XCTAssertEqual(store.object(forKey: Preference.chatScale) as? Int, new)
            XCTAssertNil(store.object(forKey: "chatTextSize"))
        }
        XCTAssertEqual(AppZoom.factor(150, width: 402), 1.5)
        XCTAssertEqual(AppZoom.factor(150, width: 375), 1.5)
        XCTAssertEqual(AppZoom.factor(150, width: 300), 1.2, "a narrow window")
        XCTAssertEqual(AppZoom.factor(110, width: 200), 1, "never smaller than normal for that")
        XCTAssertEqual(AppZoom.factor(85, width: 200), 0.85)
        XCTAssertNil(AppZoom.next(after: 150))
        XCTAssertEqual(AppZoom.next(before: 100), 90)
    }
}
