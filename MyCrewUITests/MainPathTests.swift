import XCTest

/// The way a person goes, on whatever device the tests run. Needs `tools/run.sh fake`.
@MainActor
final class MainPathTests: XCTestCase {
    private let app = XCUIApplication()
    private let world = "demo-ui-" + UUID().uuidString.prefix(8).lowercased()
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() async throws {
        continueAfterFailure = false
        // An iPad upright: TEST_RUNNER_UPRIGHT=1 xcodebuild …
        XCUIDevice.shared.orientation = isPad && ProcessInfo.processInfo.environment["UPRIGHT"] == nil ? .landscapeLeft : .portrait
        XCUIDevice.shared.appearance = .light
    }

    // MARK: Helpers

    private func link(_ token: String? = nil, host: String = "127.0.0.1") -> String { "http://\(host):5610/?token=\(token ?? world)" }

    private func launch(codes: [String] = [], reset: Bool = true, language: String = "en", extra: [String] = []) {
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language == "de" ? "de_DE" : "en_US"] + extra
        app.launchEnvironment = ["MYCREW_RESET": reset ? "1" : "0", "MYCREW_CODES": codes.joined(separator: " ")]
        // A whole run at another app zoom: TEST_RUNNER_ZOOM=150 xcodebuild …
        if let zoom = ProcessInfo.processInfo.environment["ZOOM"] { app.launchArguments += ["-zoom", zoom] }
        app.launch()
    }

    private func connect() {
        launch(codes: [link()])
        tap(app.buttons["Scan QR code"])
        XCTAssertTrue(text("Update the recipe page").waitForExistence(timeout: 30))
    }

    @discardableResult
    private func control(_ action: String) async throws -> [String: Any] {
        var request = URLRequest(url: try XCTUnwrap(URL(string: "http://127.0.0.1:5610/__test/\(world)/\(action)")))
        request.httpMethod = "POST"
        return try JSONSerialization.jsonObject(with: await URLSession.shared.data(for: request).0) as? [String: Any] ?? [:]
    }

    /// Any element whose label contains the words: rows and cards read as one piece.
    private func text(_ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    private func see(_ part: String, timeout: TimeInterval = 30, line: UInt = #line) {
        XCTAssertTrue(text(part).waitForExistence(timeout: timeout), "missing: \(part)", line: line)
    }

    private func tap(_ query: XCUIElement, line: UInt = #line) {
        let element = query.firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 30), "missing: \(element)", line: line)
        // After typing by a test the simulator's keyboard leaves and comes back; a tap must not hit where the button just was.
        var last = CGRect.null
        for _ in 0..<20 where element.frame != last {
            last = element.frame
            Thread.sleep(forTimeInterval: 0.3)
        }
        element.tap()
    }

    private func type(_ words: String) {
        let field = app.descendants(matching: .any)["composer"].firstMatch
        tap(field)
        field.typeText(words)
    }

    /// Says something once the turn before is over.
    private func say(_ words: String) {
        XCTAssertTrue(app.buttons["Stop reply"].waitForNonExistence(timeout: 30))
        type(words)
        tap(app.buttons["Send"])
    }

    private func shot(_ name: String) {
        // Cards and pages fade in.
        Thread.sleep(forTimeInterval: 1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = (isPad ? "ipad-" : "iphone-") + name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The lists are in a drawer on iPhone and beside the chat on iPad.
    private func openLists() {
        if app.buttons["Show sidebar"].waitForExistence(timeout: 3) { tap(app.buttons["Show sidebar"]) }
    }

    /// On iPad the keyboard lies over the lower end of the rail.
    private func hideKeyboard() {
        let key = app.keyboards.buttons["Hide keyboard"].firstMatch
        guard isPad, key.waitForExistence(timeout: 3) else { return }
        key.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 30))
    }

    private func newSession(_ words: String) {
        type(words)
        tap(app.buttons["Send"])
    }

    // MARK: The main path

    /// The simulator swallows the first key of a hardware keyboard after each start.
    private func wakeKeys() {
        app.typeKey(.F5, modifierFlags: [])
        sleep(1)
    }

    func testMainPath() async throws {
        launch(codes: [link()])
        XCTAssertTrue(app.buttons["Scan QR code"].waitForExistence(timeout: 30))
        shot("connect")
        tap(app.buttons["Scan QR code"])
        see("Update the recipe page")
        see("Sort the photos")
        shot("sessions")

        tap(app.buttons["New session"].firstMatch)
        see("Where should we start?")
        shot("new-session")
        newSession("use tools please")
        see("tests pass", timeout: 40)
        tap(app.buttons["Worked through 3 steps"])
        tap(app.buttons["Done: cat index.html"])
        see("<h1>Recipes</h1>")
        let change = app.buttons["recipes.css, 1 line removed, 2 added"].firstMatch
        tap(change)
        // Below the keyboard the first tap only scrolls to it.
        if !text("Added:   border-radius: 16px;").waitForExistence(timeout: 5) { tap(change) }
        see("Added:   border-radius: 16px;")
        shot("chat-reply")

        tap(app.buttons.matching(NSPredicate(format: "label == 'Quote message'")).allElementsBoundByIndex.last ?? app.buttons["Quote message"])
        see("Quoting Kiro Crew")
        shot("chat-quote")
        say("and one more thing")
        see("You said:")
        shot("chat-quote-sent")

        say("please allow")
        see("Waiting for approval")
        see("npm install --save-dev prettier")
        XCTAssertFalse(app.descendants(matching: .any)["composer"].firstMatch.exists, "the card takes the place of the text field")
        shot("chat-approval")
        tap(app.buttons["Allow once"])
        see("The formatter is installed.")

        say("please allow")
        tap(app.buttons["Reject"])
        see("I left everything as it was.")

        say("a question")
        see("1 of 2")
        shot("chat-question")
        XCTAssertTrue(app.buttons["Stop reply"].isHittable, "the text field stays above the keyboard")
        XCTAssertLessThan(app.buttons["Stop reply"].frame.maxY, app.keyboards.firstMatch.frame.minY)
        tap(app.buttons["Green, Fresh"])
        tap(app.buttons["Next"])
        tap(app.buttons["Header"])
        tap(app.buttons["Submit"])
        see("You chose:")

        say("options")
        tap(app.buttons["Yes, continue"])
        see("You said: Yes, continue")

        say("slow")
        see("This is a long answer")
        shot("chat-running")
        tap(app.buttons["Stop reply"])
        XCTAssertTrue(app.buttons["Stop reply"].waitForNonExistence(timeout: 30))
        let state = try await control("state")
        XCTAssertEqual(state["sends"] as? Int, 8, "nothing was sent twice")
    }

    // MARK: What replies hold

    func testFormattedReply() async throws {
        connect()
        tap(app.buttons["New session"])
        newSession("markdown please")
        XCTAssertTrue(app.buttons["Looks good"].waitForExistence(timeout: 40))
        for raw in ["|---", "**", "~~", "[OPTIONS", "keep-visible", "<mcwidget", "- [x]", "```"] { XCTAssertFalse(text(raw).exists, "raw: \(raw)") }
        see("A lone # or | or * stays as it is, 3 * 4 = 12 and a | b too.")
        see("Recipe calendar")
        see("Open on your Mac")
        shot("format-end")
        let chat = app.scrollViews.containing(.any, identifier: "reply").firstMatch
        chat.swipeDown(velocity: .fast)
        if !isPad { chat.swipeDown(velocity: .fast) }
        see("What I changed")
        XCTAssertTrue(app.descendants(matching: .any)["table"].firstMatch.exists)
        shot("format")
        XCUIDevice.shared.appearance = .dark
        shot("format-dark")
        XCUIDevice.shared.appearance = .light
        tap(app.buttons["Go to the end"])
        tap(app.buttons["Change the *table*"])
        see("You said: Change the")
        XCTAssertFalse(app.buttons["Looks good"].exists, "answered")
    }

    func testPictureInAReply() async throws {
        connect()
        tap(app.buttons["New session"])
        newSession("pictures please")
        see("Both use the same colours.")
        let light = app.buttons["MyRecipes on iPhone, light and dark"].firstMatch, dark = app.buttons["dark.png"].firstMatch
        XCTAssertTrue(light.waitForExistence(timeout: 30))
        XCTAssertLessThan(light.frame.minY, text("And in the evening").frame.minY, "the picture stands where the reply puts it")
        XCTAssertGreaterThan(dark.frame.minY, text("And in the evening").frame.minY)
        shot("pictures")
        tap(light)
        XCTAssertTrue(app.images["whole picture"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["Share"].exists)
        see("light.png")
        let before = app.images["whole picture"].frame.width
        app.images["whole picture"].pinch(withScale: 2.5, velocity: 2)
        XCTAssertGreaterThan(app.images["whole picture"].frame.width, before * 1.1)
        shot("picture-open")
        tap(app.buttons["Close"])
        XCTAssertTrue(app.images["whole picture"].waitForNonExistence(timeout: 30))
    }

    func testFilesInAReply() async throws {
        connect()
        tap(app.buttons["New session"])
        newSession("paths please")
        see("Run npm test")
        XCTAssertTrue(app.buttons["Stop reply"].waitForNonExistence(timeout: 30))
        shot("paths")
        func open(_ path: String) { tap(app.links[path].firstMatch.exists ? app.links[path] : text(path)) }

        open("/Users/alex/site/plan.md")
        see("Plan for the recipe page")
        XCTAssertTrue(app.descendants(matching: .any)["table"].firstMatch.exists)
        XCTAssertTrue(app.buttons["Share"].exists)
        shot("file-md")
        tap(app.buttons["Close"])

        open("/Users/alex/site/Recipe.swift:4")
        let code = app.textViews["file text"].firstMatch
        XCTAssertTrue(code.waitForExistence(timeout: 30))
        XCTAssertTrue((code.value as? String ?? "").contains("struct Recipe"))
        shot("file-code")
        tap(app.buttons["Close"])

        open("/Users/alex/site/recipes.pdf")
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 30))
        shot("file-pdf")
        tap(app.buttons["Close"])

        open("/Users/alex/site/backup.zip")
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 30))
        shot("file-zip")
        tap(app.buttons["Close"])

        open("/Users/alex/site/notes")
        see("This is a folder. Open it on your Mac.")
        tap(app.buttons["Close"])

        open("/Users/alex/site/gone.md")
        see("This file no longer exists, or your Mac keeps it private.")
        shot("file-missing")
        tap(app.buttons["Close"])
        see("These files belong to it")
    }

    func testBotsSettingsAndSignOut() async throws {
        connect()
        tap(app.buttons["Bots"])
        see("Tom")
        shot("bots")
        tap(text("Lena"))
        say("hello Lena")
        see("You said: hello Lena")
        shot("bot-chat")
        hideKeyboard()
        openLists()
        tap(app.buttons["Settings"])
        see("Connected")
        see("127.0.0.1")
        XCTAssertFalse(text("Your own domain").exists, "no domain sign-in here")
        shot("settings")

        // The next start: signed in, content at once.
        launch(reset: false)
        see("Update the recipe page")
        tap(app.buttons["Settings"])
        tap(app.buttons["Sign out"])
        see("Your sessions stay on your Mac.")
        tap(app.sheets.buttons["Sign out"].exists ? app.sheets.buttons["Sign out"] : app.popovers.buttons["Sign out"])
        XCTAssertTrue(app.buttons["Scan QR code"].waitForExistence(timeout: 30))
        let state = try await control("state")
        XCTAssertEqual(state["devices"] as? Int, 0)
        launch(reset: false)
        XCTAssertTrue(app.buttons["Scan QR code"].waitForExistence(timeout: 30))
    }

    /// What a conductor's workers do is shown and answered in the conductor's chat, not in a list of their own.
    func testWorkersBelongToTheirConductor() async throws {
        connect()
        see("Plan the party")
        for worker in ["Write the invitations", "Order the cake", "Shopping list for Lena"] { XCTAssertFalse(text(worker).exists, worker) }
        try await control("worker-asks")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Plan the party' AND label CONTAINS '1 needs you'")).firstMatch.waitForExistence(timeout: 30))
        shot("workers-list")
        tap(text("Plan the party"))
        see("Waiting for approval")
        see("From Nora · Order the cake")
        XCTAssertTrue(app.descendants(matching: .any)["composer"].firstMatch.exists, "the conductor can still be written to")
        shot("worker-approval")
        tap(app.buttons["Allow once"])
        XCTAssertTrue(text("From Nora · Order the cake").waitForNonExistence(timeout: 30))
        try await control("worker-asks?title=Write%20the%20invitations")
        see("From Write the invitations")
        tap(app.buttons["Reject"])
        XCTAssertTrue(text("From Write the invitations").waitForNonExistence(timeout: 30))

        // Its conductor is closed, so nothing else shows it. It can be read.
        openLists()
        tap(text("Left over worker"))
        see("This chat belongs to a conductor that is closed")
        see("I am on it.")
        XCTAssertFalse(app.descendants(matching: .any)["composer"].firstMatch.exists)
        XCTAssertFalse(app.buttons["Quote message"].exists)
        shot("worker-read-only")
    }

    /// On the right is what belongs to the open chat, first of all who works for it.
    func testCrewPanel() async throws {
        connect()
        tap(text("Plan the party"))
        try await control("worker-asks")
        try await control("worker-works")
        let open = app.buttons["Open side panel"].firstMatch, close = app.buttons["Close side panel"].firstMatch
        await fulfillment(of: [expectation(for: NSPredicate(format: "value == 'needs you'"), evaluatedWith: open)], timeout: 30)
        shot("crew-dot")
        tap(open)
        let cards = app.buttons.matching(identifier: "worker")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 30))
        see("2 finished")
        let labels = cards.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(labels.count, 4, "the finished ones are only counted: \(labels)")
        for (label, words) in zip(labels, [["Nora", "Needs approval", "Order the cake", "Wants to install"], ["Write the invitations", "Working"],
                                           ["Tom", "Interrupted", "Choose the music", "The last turn got no reply"], ["Print the menu", "Not started", "Alex-Mini"]]) {
            for word in words { XCTAssertTrue(label.contains(word), "\(word) in \(label)") }
        }
        shot("crew")
        cards.element(boundBy: 3).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(app.buttons["Back to Crew"].waitForExistence(timeout: 2), "no chat here for work on another computer")

        tap(cards.firstMatch)
        XCTAssertTrue(app.buttons["Back to Crew"].waitForExistence(timeout: 30))
        see("View only")
        see("You answer it in the main chat.")
        shot("crew-worker")
        tap(app.buttons["Back to Crew"])
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 30))
        tap(cards.firstMatch)
        tap(app.buttons["Show"])
        tap(app.buttons["Allow once"])
        XCTAssertTrue(text("From Nora · Order the cake").waitForNonExistence(timeout: 30))
        shot("crew-answered")

        // Another chat has a panel of its own, and nobody works there.
        if !close.exists { tap(open) }
        tap(close)
        XCTAssertTrue(cards.firstMatch.waitForNonExistence(timeout: 10))
        openLists()
        tap(text("Update the recipe page"))
        XCTAssertTrue(open.waitForExistence(timeout: 30), "a panel never opens by itself")
        tap(open)
        XCTAssertTrue(app.buttons["Files"].firstMatch.isSelected, "nobody works here, so the files come first")
        tap(app.buttons["Crew"])
        see("No crew at work")
        shot("crew-empty")
    }

    /// The files of a chat: what the agent edited, the whole project, a file in the panel, and the lines that changed.
    func testFilesPanel() async throws {
        connect()
        tap(text("Update the recipe page"))
        tap(app.buttons["Open side panel"])
        let edited = app.buttons.matching(identifier: "edited file")
        XCTAssertTrue(edited.firstMatch.waitForExistence(timeout: 30))
        let labels = edited.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(labels.count, 5)
        XCTAssertTrue(labels[0].contains("recipes.css") && labels[0].contains("pages"), labels[0])
        XCTAssertTrue(labels[3].contains("Deleted"))
        XCTAssertFalse(edited.element(boundBy: 3).isEnabled)
        shot("files")

        tap(edited.firstMatch)
        let back = app.buttons["Back to Files"].firstMatch, code = app.textViews["file text"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 30))
        XCTAssertTrue(code.waitForExistence(timeout: 30))
        XCTAssertTrue((code.value as? String ?? "").contains("border-radius"))
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 30))
        shot("files-code")
        code.swipeUp(velocity: .slow)
        shot("files-code-scrolled")
        tap(back)
        tap(edited.element(boundBy: 2))
        see("Twelve pictures in")
        XCTAssertTrue(app.buttons["picture"].waitForExistence(timeout: 30), "a picture beside the file")
        shot("files-md")
        tap(back)

        tap(app.buttons["Browse"])
        tap(app.buttons["pages"])
        let search = app.buttons["search.html"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        shot("files-browse")
        tap(app.buttons["pages"])
        XCTAssertTrue(search.waitForNonExistence(timeout: 10))
        tap(app.buttons["backup.zip"])
        see("No preview for this file")
        XCTAssertTrue(app.buttons["Share"].waitForExistence(timeout: 30))
        shot("files-zip")
        tap(back)

        tap(app.buttons["Changes"])
        let changed = app.buttons.matching(identifier: "changed file")
        see("Added:   border-radius: 16px;")
        XCTAssertEqual(changed.count, 5)
        XCTAssertTrue(changed.firstMatch.label.contains("1 line removed, 2 added"), changed.firstMatch.label)
        shot("changes")
        tap(changed.element(boundBy: 4))
        see("This change can't be shown")
        XCTAssertFalse(text("Added:   border-radius: 16px;").exists, "one stands open at a time")
        shot("changes-hidden")
    }

    /// Nothing there, and an answer that does not come.
    func testFilesPanelWithoutFiles() async throws {
        connect()
        tap(text("Plan the garden"))
        tap(app.buttons["Open side panel"])
        see("No files edited in this chat yet")
        shot("files-empty")
        tap(app.buttons["Browse the project folder"])
        see("No project directory is set for this chat")
        tap(app.buttons["Changes"])
        see("No changes yet")
        if app.buttons["Close side panel"].exists { tap(app.buttons["Close side panel"]) }
        openLists()
        tap(text("Update the recipe page"))
        try await control("no-tree")
        tap(app.buttons["Open side panel"])
        tap(app.buttons["Browse"])
        see("Couldn't load this")
        shot("files-failed")
        try await control("no-tree?on=0")
        tap(app.buttons["Try again"])
        see("plan.md")
    }

    /// Where the panel stands, how wide it is, and what it remembers.
    func testPanelPlaces() async throws {
        try XCTSkipIf(!isPad, "always over the chat here")
        connect()
        tap(text("Plan the garden"))
        let open = app.buttons["Open side panel"].firstMatch
        let panel = app.descendants(matching: .any)["side panel"].firstMatch, sidebar = app.buttons["Bots"].firstMatch
        tap(open)
        XCTAssertTrue(panel.waitForExistence(timeout: 30))
        tap(app.buttons["Hide sidebar"])
        XCTAssertTrue(sidebar.waitForNonExistence(timeout: 10))
        let standard = panel.frame.width
        XCTAssertGreaterThan(standard, 400)
        shot("panel-wide")
        func pull(by x: CGFloat) {
            let grip = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: panel.frame.minX - 4, dy: panel.frame.midY))
            grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: x, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        pull(by: -100)
        let wide = panel.frame.width
        XCTAssertEqual(wide, standard + 100, accuracy: 12)
        tap(app.buttons["Show sidebar"])

        launch(reset: false)
        tap(text("Plan the garden"))
        XCTAssertTrue(panel.waitForExistence(timeout: 30), "open as it was left")
        tap(app.buttons["Hide sidebar"])
        XCTAssertTrue(sidebar.waitForNonExistence(timeout: 10))
        XCTAssertEqual(panel.frame.width, wide, accuracy: 2)
        pull(by: panel.frame.width - 150)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10), "dragged away")
        wakeKeys()
        app.typeKey("i", modifierFlags: [.command, .control])
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "the keyboard opens it")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(panel.waitForNonExistence(timeout: 30), "upright it would cover the chat, so it starts closed")
        tap(open)
        XCTAssertTrue(panel.waitForExistence(timeout: 30))
        shot("panel-portrait")
        XCTAssertEqual(panel.frame.width, 400, accuracy: 2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.6)).tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10), "a tap beside it closes it")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.995, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)))
        XCTAssertTrue(panel.waitForExistence(timeout: 10), "a swipe from the right edge opens it")
        wakeKeys()
        // The system turns Cmd-. into Escape. A plain Escape from the test never reaches an app in the simulator.
        app.typeKey(".", modifierFlags: .command)
        XCTAssertTrue(panel.waitForNonExistence(timeout: 10), "Escape closes it")
    }

    /// Without room for three, the sidebar steps aside while the panel is open.
    func testPanelTakesTheRoomOfTheSidebar() async throws {
        try XCTSkipIf(!isPad || ProcessInfo.processInfo.environment["ZOOM"] != nil)
        launch(codes: [link()], extra: ["-zoom", "110"])
        tap(app.buttons["Scan QR code"])
        tap(text("Plan the garden"))
        let sidebar = app.buttons["Bots"].firstMatch
        tap(app.buttons["Open side panel"])
        XCTAssertTrue(sidebar.waitForNonExistence(timeout: 10))
        shot("panel-no-room")
        tap(app.buttons["Close side panel"])
        XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "back as it was")
        tap(app.buttons["Open side panel"])
        XCTAssertTrue(sidebar.waitForNonExistence(timeout: 10))
        tap(app.buttons["Show sidebar"])
        XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "the one asked for last stays")
        XCTAssertFalse(app.descendants(matching: .any)["side panel"].firstMatch.exists)
    }

    func testThemes() async throws {
        connect()
        tap(app.buttons["Settings"])
        tap(text("Same as Kiro Crew"))
        see("Follows the theme on your Mac.")
        XCTAssertTrue(app.buttons["Dracula"].isSelected)
        tap(app.buttons["Dark"])
        see("Off, because you picked a theme here.")
        shot("themes")
        tap(app.buttons["Solarized"])
        XCTAssertTrue(app.buttons["Solarized"].isSelected)
        shot("themes-solarized")
        tap(app.buttons["Scheduled"])
        see("Light from")
        // The Mac's own theme was never touched, and following it again brings it back.
        try await control("set-theme?color=nord&mode=light")
        tap(app.buttons["Back"])
        see("Solarized")
        launch(reset: false)
        see("Update the recipe page")
        tap(app.buttons["Settings"])
        see("Solarized")
        tap(text("Solarized"))
        app.switches.firstMatch.switches.firstMatch.tap()
        see("Follows the theme on your Mac.")
        XCTAssertTrue(app.buttons["Nord"].isSelected)
    }

    /// The four ghosts, in light and dark, for a session and for a bot.
    func testThinkingGhosts() async throws {
        for look in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = look
            connect()
            tap(text("Update the recipe page"))
            say("think about it")
            see("Thinking")
            shot(look == .dark ? "dark-thinking" : "thinking")
            see("I thought about it.")
        }
        openLists()
        tap(app.buttons["Bots"])
        shot("dark-bots")
        tap(text("Tom"))
        say("think about it")
        see("Thinking")
        shot("dark-bot-thinking")
    }

    /// Pictures of the Mac's 21 themes, light and dark, and of the one somebody made.
    func testEveryTheme() async throws {
        connect()
        tap(text("Update the recipe page"))
        say("please allow")
        see("Waiting for approval")
        let themes = """
            emerald monokai solarized amber dracula nord rosepine catppuccin tokyonight gruvbox ice \
            amoled kiro intellij highcontrast everforest amoled-midnight amoled-grey-calm nu-disco amethyst-oled colorblind beach
            """.split(separator: " ")
        for theme in themes {
            for mode in ["light", "dark"] {
                try await control("set-theme?color=\(theme)&mode=\(mode)")
                try await control("drop")
                try await Task.sleep(for: .seconds(2))
                shot("theme-\(theme)-\(mode)")
            }
        }
    }

    /// Colours made on this device: they show at once, stay after a new start and can be deleted.
    func testMakeOwnColours() async throws {
        connect()
        tap(app.buttons["Settings"])
        tap(text("Same as Kiro Crew"))
        let make = app.buttons["Make your own colours"]
        XCTAssertTrue(make.waitForExistence(timeout: 30))
        for _ in 0..<8 where !make.isHittable { app.swipeUp() }
        shot("themes-more")
        tap(make)
        see("Behind everything")
        XCTAssertFalse(app.buttons["Save"].isEnabled, "it needs a name")
        tap(app.textFields["Theme name"])
        app.textFields["Theme name"].typeText("My garden")
        shot("theme-editor")
        tap(app.buttons["Save"])
        let tile = app.buttons["My garden"]
        XCTAssertTrue(tile.waitForExistence(timeout: 30))
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        XCTAssertTrue(tile.isSelected)
        shot("themes-own")
        tile.press(forDuration: 1.2)
        tap(app.buttons["Delete"])
        see("Delete this theme?")
        app.buttons.matching(identifier: "Delete").allElementsBoundByIndex.last?.tap()
        XCTAssertTrue(tile.waitForNonExistence(timeout: 30))
    }

    /// A selected part of a message goes into the draft.
    func testQuoteSelectedText() async throws {
        connect()
        tap(text("Update the recipe page"))
        see("I made the text larger")
        // On iPad the list beside the chat has the same words.
        func inReply(_ words: String) -> XCUIElement {
            app.descendants(matching: .any)["reply"].firstMatch.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
        }
        inReply("I made the text larger").press(forDuration: 1.2)
        let quote = app.menuItems["Quote"].firstMatch
        XCTAssertTrue(quote.waitForExistence(timeout: 30))
        shot("chat-quote-select")
        quote.tap()
        let field = app.descendants(matching: .any)["composer"].firstMatch
        let isQuoted = NSPredicate(format: "value BEGINSWITH '> '")
        await fulfillment(of: [expectation(for: isQuoted, evaluatedWith: field)], timeout: 30)
        shot("chat-quote-text")
        tap(app.buttons["Send"])
        see("You said: >")

        // A cell of a table is text like any other.
        launch(reset: false)
        tap(app.buttons["New session"])
        newSession("markdown please")
        XCTAssertTrue(app.buttons["Looks good"].waitForExistence(timeout: 40))
        // By position: on iPad XCUITest finds no point of its own to press in a cell.
        let cell = inReply("Potatoes")
        XCTAssertTrue(cell.waitForExistence(timeout: 30))
        cell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
        XCTAssertTrue(quote.waitForExistence(timeout: 30))
        quote.tap()
        // Beside a table one look at the field can take 30 seconds on a slow machine, so leave time for several.
        await fulfillment(of: [expectation(for: NSPredicate(format: "value BEGINSWITH '> Potatoes'"), evaluatedWith: field)], timeout: 120)
    }

    /// Over scrolled content iOS once took the taps meant for the buttons on top.
    func testTopButtonsOverScrolledContent() async throws {
        connect()
        tap(text("Plan the garden"))
        XCTAssertTrue(app.descendants(matching: .any)["composer"].firstMatch.waitForExistence(timeout: 30))
        try await Task.sleep(for: .seconds(3))
        shot("top-chat")
        if !isPad {
            for _ in 1...3 {
                app.buttons["Show sidebar"].firstMatch.tap()
                XCTAssertTrue(app.buttons["Bots"].waitForExistence(timeout: 10), "the lists open")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
                XCTAssertTrue(app.buttons["Bots"].waitForNonExistence(timeout: 10))
            }
        }
        // Without `tap`, which waits: the first touch has to do it.
        app.buttons["Open side panel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Changes"].waitForExistence(timeout: 10), "the panel opens over a scrolled chat")
        app.buttons["Close side panel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Changes"].waitForNonExistence(timeout: 10))
        openLists()
        app.buttons["Settings"].firstMatch.tap()
        tap(text("Same as Kiro Crew"))
        XCTAssertTrue(app.buttons["Dracula"].waitForExistence(timeout: 30))
        app.swipeUp()
        app.swipeUp()
        shot("top-themes")
        app.buttons["Back"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Dracula"].waitForNonExistence(timeout: 10), "Back works while the themes are scrolled")
    }

    /// On an iPad in landscape the lists can be put away, and stay away.
    func testSidebarCanBePutAway() async throws {
        try XCTSkipIf(!isPad, "a drawer here")
        connect()
        tap(text("Plan the garden"))
        see("Garden note 130")
        let words = app.staticTexts["Garden note 124"].firstMatch
        shot("sidebar")
        tap(app.buttons["Hide sidebar"])
        let gone = app.buttons["Bots"].firstMatch
        XCTAssertTrue(gone.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.textFields["Search sessions…"].exists)
        XCTAssertEqual(app.descendants(matching: .any)["title"].firstMatch.label, "Plan the garden", "gone from the screen, not for VoiceOver")
        XCTAssertTrue(words.isHittable, "the chat stays where it was")
        shot("sidebar-hidden")
        say("still works")
        see("You said: still works")
        hideKeyboard()
        try await control("worker-asks")
        let isMarked = NSPredicate(format: "value == 'needs you'")
        await fulfillment(of: [expectation(for: isMarked, evaluatedWith: app.buttons["Show sidebar"].firstMatch)], timeout: 30)
        shot("sidebar-hidden-waiting")

        launch(reset: false)
        XCTAssertTrue(app.buttons["Show sidebar"].waitForExistence(timeout: 30))
        XCTAssertFalse(gone.exists, "still away after a new start")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(gone.waitForExistence(timeout: 30), "upright it is the drawer, open at the start")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(gone.waitForNonExistence(timeout: 30), "still away after turning")
        tap(app.buttons["Show sidebar"])
        tap(app.buttons["Settings"])
        see("Connected")
        XCTAssertFalse(app.buttons["Hide sidebar"].exists, "the way out of the settings always shows")
        shot("sidebar-settings")
        tap(app.buttons["Bots"])
        tap(text("Lena"))
        shot("sidebar-bot")
        tap(app.buttons["Hide sidebar"])
        XCTAssertTrue(gone.waitForNonExistence(timeout: 10))
        shot("sidebar-hidden-bot")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.004, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)))
        XCTAssertTrue(gone.waitForExistence(timeout: 10), "a swipe from the edge opens it")
        tap(app.buttons["Sessions"])
        see("Plan the party")
        text("Plan the garden").swipeLeft(velocity: .fast)
        XCTAssertTrue(gone.waitForNonExistence(timeout: 10), "a swipe on the list closes it")
        wakeKeys()
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(gone.waitForExistence(timeout: 10), "the keyboard opens it")
    }

    func testChatTextGrowsUnderTwoFingers() async throws {
        connect()
        tap(text("Plan the garden"))
        see("Garden note 130")
        app.swipeDown()
        let list = app.scrollViews.containing(.staticText, identifier: "Garden note 124").firstMatch
        let middle = app.frame.midY
        func nearest() -> XCUIElement {
            let notes = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Garden note'")).allElementsBoundByIndex
            return app.staticTexts[notes.min { abs($0.frame.midY - middle) < abs($1.frame.midY - middle) }!.label].firstMatch
        }
        let note = nearest(), before = note.frame
        shot("pinch-before")
        list.pinch(withScale: 1.6, velocity: 1)
        XCTAssertGreaterThan(note.frame.height, before.height * 1.25)
        XCTAssertLessThan(abs(note.frame.midY - before.midY), 90, "the place under the fingers stays")
        shot("pinch-large")
        let large = note.frame.height
        // One finger still scrolls, and the size stays.
        list.swipeUp()
        list.swipeDown()
        XCTAssertEqual(nearest().frame.height, large, accuracy: 2)

        launch(reset: false)
        openLists()
        tap(app.buttons["Settings"])
        let size = app.sliders["Chat text size"].firstMatch
        for _ in 0..<4 where !size.exists || !size.isHittable { app.swipeUp() }
        XCTAssertNotEqual(size.value as? String, "100 %", "kept after a new start")
        shot("chat-size-setting")
        tap(app.buttons["Reset chat text size"])
        XCTAssertEqual(size.value as? String, "100 %")
        size.adjust(toNormalizedSliderPosition: 1)
        XCTAssertGreaterThan(Int((size.value as? String ?? "").prefix(3)) ?? 0, 190)
        shot("chat-size-setting-largest")
        openLists()
        tap(app.buttons["Sessions"])
        tap(text("Update the recipe page"))
        see("larger")
        shot("chat-largest")
    }

    func testAppZoom() async throws {
        connect()
        openLists()
        tap(app.buttons["Settings"])
        let out = app.buttons["Zoom out"].firstMatch, more = app.buttons["Zoom in"].firstMatch
        let row = app.descendants(matching: .any)["app-zoom"].firstMatch
        let normal = row.frame.height
        shot("zoom-100-settings")
        tap(out)
        tap(out)
        XCTAssertFalse(out.isEnabled)
        XCTAssertTrue(row.label.contains("85"))
        XCTAssertGreaterThanOrEqual(more.frame.height, 44)
        shot("zoom-85-settings")
        for _ in 0..<5 { tap(more) }
        XCTAssertFalse(more.isEnabled)
        XCTAssertTrue(row.label.contains("150"))
        XCTAssertEqual(row.frame.height, normal * 1.5, accuracy: 4)
        shot("zoom-150-settings")
        launch(reset: false)
        if isPad {
            wakeKeys()
            app.typeKey("-", modifierFlags: .command)
        } else {
            openLists()
            tap(app.buttons["Settings"])
            tap(out)
        }
        if isPad {
            if app.buttons["Show sidebar"].exists { tap(app.buttons["Show sidebar"]) }
            tap(app.buttons["Settings"])
        }
        XCTAssertTrue(row.label.contains("125"), "kept, and one step less")
        tap(app.buttons["Reset app zoom"])
        XCTAssertTrue(row.label.contains("100"))
        guard isPad else { return }
        app.typeKey("+", modifierFlags: .command)
        XCTAssertTrue(row.label.contains("110"))
        app.typeKey("0", modifierFlags: .command)
        XCTAssertTrue(row.label.contains("100"))
    }

    func testDrawerAndDark() async throws {
        XCUIDevice.shared.appearance = .dark
        connect()
        shot("dark-sessions")
        tap(text("Update the recipe page"))
        see("Dark mode")
        shot("dark-chat")
        try XCTSkipIf(isPad, "no drawer here")
        XCTAssertTrue(app.buttons["Bots"].waitForNonExistence(timeout: 30), "the drawer is closed")
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertTrue(app.buttons["Bots"].waitForExistence(timeout: 30), "a swipe from the edge opens it")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Bots"].waitForNonExistence(timeout: 30), "a tap beside it closes it")
        type("please allow")
        tap(app.buttons["Send"])
        see("Waiting for approval")
        shot("dark-approval")
    }

    // MARK: Ways in

    func testOwnDomainAndItsExpiry() async throws {
        launch(codes: [link(host: "localhost")])
        tap(app.buttons["Scan QR code"])
        see("Sign in to your domain")
        shot("domain-sign-in")
        tap(app.buttons["Sign in"])
        tap(app.webViews.links["Use a wrong account"])
        see("No access")
        shot("domain-no-access")
        tap(app.buttons["Sign in again"])
        XCTAssertTrue(app.webViews.links["Let me in"].waitForExistence(timeout: 30))
        shot("domain-page")
        tap(app.webViews.links["Let me in"])
        see("Update the recipe page")

        tap(text("Update the recipe page"))
        type("my draft")
        let before = try await control("state")["refresh"] as? Int
        try await control("expire-door")
        see("Your chat and draft stay here")
        see("Your sign-in to localhost has ended")
        XCTAssertFalse(app.buttons["Send"].isEnabled)
        XCTAssertFalse(text("Mac not reachable").exists)
        shot("domain-expired")
        let after = try await control("state")["refresh"] as? Int
        XCTAssertEqual(before, after, "the Kiro Crew sign-in is not touched")

        tap(app.buttons["Sign in"])
        tap(app.webViews.links["Let me in"])
        XCTAssertTrue(text("Your chat and draft stay here").waitForNonExistence(timeout: 30))
        XCTAssertEqual(app.descendants(matching: .any)["composer"].firstMatch.value as? String, "my draft")
        XCTAssertTrue(app.buttons["Send"].isEnabled)
        let state = try await control("state")
        XCTAssertFalse((state["user_messages"] as? [String] ?? []).contains("my draft"), "nothing is sent by itself")
    }

    func testExpiredCodePasteAndSecondCode() async throws {
        launch(codes: [link("expired-1"), "https://example.com/other"])
        tap(app.buttons["Scan QR code"])
        see("The code has expired")
        shot("code-expired")
        tap(app.buttons["Scan new code"])
        // The second code is not one of Kiro Crew's; the camera stays open.
        see("This device has no camera")
        UIPasteboard.general.string = "no link at all"
        tap(app.buttons["Close"])
        tap(app.descendants(matching: .any)["paste-link"].firstMatch)
        see("No link found")
        tap(app.buttons["OK"])
        UIPasteboard.general.string = link()
        tap(app.descendants(matching: .any)["paste-link"].firstMatch)
        see("Update the recipe page")
    }

    func testKiroCrewSignInRunsOut() async throws {
        launch(codes: [link(), link()])
        tap(app.buttons["Scan QR code"])
        tap(text("Update the recipe page"))
        type("still here")
        try await control("revoke")
        see("Your Kiro Crew sign-in has ended")
        shot("sign-in-again")
        tap(app.buttons["Scan code"])
        tap(app.buttons["Scan QR code"])
        XCTAssertTrue(text("Your Kiro Crew sign-in has ended").waitForNonExistence(timeout: 30))
        XCTAssertEqual(app.descendants(matching: .any)["composer"].firstMatch.value as? String, "still here")
    }

    // MARK: Trouble

    func testMacNotReachableAndBack() async throws {
        connect()
        try await control("down?seconds=12")
        see("Mac not reachable")
        see("Update the recipe page")
        shot("offline")
        XCTAssertTrue(text("Mac not reachable").waitForNonExistence(timeout: 40))
    }

    func testUpdateNotice() async throws {
        connect()
        try await control("incompatible")
        launch(reset: false)
        see("MyCrew needs an update")
        see("Update the recipe page")
        shot("needs-update")
    }

    func testGermanPanelWithLargeTextInTheDark() async throws {
        XCUIDevice.shared.appearance = .dark
        launch(codes: [link()], language: "de", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        tap(app.buttons["QR-Code scannen"])
        tap(text("Plan the party"))
        try await control("worker-asks")
        tap(app.buttons["Seitenpanel öffnen"])
        see("Braucht Freigabe")
        shot("german-crew")
        tap(app.buttons["Dateien"])
        see("In diesem Chat wurden noch keine Dateien bearbeitet")
        if app.buttons["Seitenpanel schließen"].exists { tap(app.buttons["Seitenpanel schließen"]) }
        if app.buttons["Seitenleiste einblenden"].exists { tap(app.buttons["Seitenleiste einblenden"]) }
        tap(text("Update the recipe page"))
        tap(app.buttons["Seitenpanel öffnen"])
        see("Gelöscht")
        shot("german-files")
        tap(app.buttons.matching(identifier: "edited file").firstMatch)
        XCTAssertTrue(app.textViews["file text"].firstMatch.waitForExistence(timeout: 30))
        shot("german-code")
        tap(app.buttons["Zurück zu Dateien"])
        tap(app.buttons["Änderungen"])
        see("Hinzugefügt:")
        shot("german-changes")
    }

    func testGermanWithLargeTextInTheDark() async throws {
        XCUIDevice.shared.appearance = .dark
        launch(codes: [link()], language: "de", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(app.buttons["QR-Code scannen"].waitForExistence(timeout: 30))
        shot("german-connect")
        tap(app.buttons["QR-Code scannen"])
        see("Update the recipe page")
        see("Fehlgeschlagen")
        shot("german-sessions")
        tap(text("Update the recipe page"))
        type("please allow")
        tap(app.buttons["Senden"])
        see("Wartet auf Freigabe")
        XCTAssertTrue(app.buttons["Einmal erlauben"].isHittable)
        XCTAssertTrue(app.buttons["Ablehnen"].isHittable)
        shot("german-approval")
    }
}
