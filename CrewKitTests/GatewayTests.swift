import XCTest
@testable import CrewKit

/// Keeps the sign-in in memory and remembers every version that was saved.
final class MemoryVault: SessionVault, @unchecked Sendable {
    private let lock = NSLock()
    private var saved: DeviceSession?
    private(set) var saves = 0

    func load() -> DeviceSession? { lock.withLock { saved } }
    func save(_ session: DeviceSession) { lock.withLock { saved = session; saves += 1 } }
    func clear() { lock.withLock { saved = nil } }
}

/// Against `tools/run.sh fake`, over real sockets.
final class GatewayTests: XCTestCase {
    private let world = "demo-" + UUID().uuidString.prefix(8).lowercased()
    private let vault = MemoryVault()
    private lazy var gateway = Gateway(vault: vault)

    private func link(_ token: String? = nil, host: String = "127.0.0.1") throws -> CrewLink {
        try CrewLink("http://\(host):5610/?token=\(token ?? world)")
    }

    @discardableResult
    private func control(_ action: String) async throws -> JSON {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:5610/__test/\(world)/\(action)")!)
        request.httpMethod = "POST"
        return try JSON(data: try await URLSession.shared.data(for: request).0)
    }

    private func assertThrows(_ expected: CrewError, _ work: () async throws -> Void, line: UInt = #line) async {
        do { try await work(); XCTFail("no error", line: line) } catch { XCTAssertEqual(error as? CrewError, expected, line: line) }
    }

    private func pass() throws -> FrontDoorPass {
        // What the sign-in page leaves behind.
        let url = URL(string: "http://localhost:5610/cdn-cgi/access/authorized?to=/api/version")!
        let done = expectation(description: "door")
        final class Stay: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
            func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
        }
        nonisolated(unsafe) var header: [String: String] = [:]
        let session = URLSession(configuration: .ephemeral, delegate: Stay(), delegateQueue: nil)
        session.dataTask(with: url) { _, response, _ in
            header = (response as? HTTPURLResponse)?.allHeaderFields as? [String: String] ?? [:]
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 5)
        return try XCTUnwrap(FrontDoorPass(cookies: HTTPCookie.cookies(withResponseHeaderFields: header, for: url), for: URL(string: "http://localhost:5610")!))
    }

    /// The crew of a conductor and of a bot. Any other chat has none, and neither has a server without that list.
    func testCrew() async throws {
        try await gateway.connect(link(), pass: nil)
        let chats = try await gateway.chats()
        func id(_ title: String) throws -> String { try XCTUnwrap(chats.first { $0.title == title }).id }
        let party = try await gateway.crew(of: id("Plan the party"))
        XCTAssertEqual(party?.active.count, 4)
        XCTAssertEqual(party?.finished, 2)
        let bot = try await gateway.crew(of: "member-lena")
        XCTAssertEqual(bot?.active.map(\.title), ["Shopping list for Lena"])
        let plain = try await gateway.crew(of: id("Plan the garden"))
        XCTAssertNil(plain)
        try await control("no-crew")
        let older = try await gateway.crew(of: id("Plan the party"))
        XCTAssertNil(older)
        XCTAssertEqual(chats.crew(of: try id("Plan the party")).active.count, 3, "the list of chats knows the open ones")
    }

    /// What the agent changed in a chat, the lines of it, and the folders of the project.
    func testProjectFiles() async throws {
        try await gateway.connect(link(), pass: nil)
        let chats = try await gateway.chats()
        let page = try XCTUnwrap(chats.first { $0.title == "Update the recipe page" }), garden = try XCTUnwrap(chats.first { $0.title == "Plan the garden" })
        let project = try XCTUnwrap(page.project)
        let files = try await gateway.editedFiles(of: page.id)
        XCTAssertEqual(files.map(\.path).map { String($0.dropFirst(project.count + 1)) }, ["pages/recipes.css", "pages/recipes.html", "notes/pictures.md", "pages/old.html", "packed.js"])
        XCTAssertEqual(files.map(\.exists), [true, true, true, false, true])
        XCTAssertEqual(try XCTUnwrap(files[0].date).timeIntervalSinceNow, -120, accuracy: 3600)
        let none = try await gateway.editedFiles(of: garden.id)
        XCTAssertEqual(none, [])

        let css = try await gateway.change(of: files[0].path, in: page.id), gone = try await gateway.change(of: files[3].path, in: page.id)
        XCTAssertEqual([css?.removed, css?.added], [1, 2])
        XCTAssertEqual([gone?.removed, gone?.added], [2, 0])
        let hidden = try await gateway.change(of: files[4].path, in: page.id), foreign = try await gateway.change(of: files[0].path, in: garden.id)
        XCTAssertNil(hidden, "the Mac no longer has the older text")
        XCTAssertNil(foreign, "another chat did not edit it")

        let top = try await gateway.folder("", of: project), pages = try await gateway.folder("pages", of: project)
        XCTAssertEqual(top.folders, ["notes", "pages", "shots"])
        XCTAssertTrue(top.files.contains("plan.md"))
        XCTAssertEqual(pages, try ProjectFolder(JSON(data: Data(#"{"paths":["pages/search.html","pages/recipes.html","pages/recipes.css","pages/a/b.css","x.md"],"directories":[]}"#.utf8)), folder: "pages"))
        XCTAssertEqual(pages.files, ["recipes.css", "recipes.html", "search.html"])
        do {
            _ = try await gateway.folder("", of: "/Users/alex/other")
            XCTFail("a folder that is no project")
        } catch CrewError.refused(let status, _, _) { XCTAssertEqual(status, 403) }
    }

    // MARK: Sign-in

    func testConnectAndRead() async throws {
        try await gateway.check(link().base, pass: nil)
        try await gateway.connect(link(), pass: nil)
        let version = try await gateway.version()
        XCTAssertEqual(version, "0.17.0")
        let chats = try await gateway.chats()
        XCTAssertTrue(chats.contains { $0.title == "Update the recipe page" })
        XCTAssertTrue(chats.contains { $0.state == .failed })
        let bots = try await gateway.bots()
        XCTAssertEqual(bots.map(\.name), ["Lena", "Tom", "Nora", "Ben"])
        let picture = try await gateway.picture(of: XCTUnwrap(bots.last))
        XCTAssertNotNil(UIImage(data: picture))
        do { _ = try await gateway.picture(of: bots[0]); XCTFail("no picture") } catch {}
        let thread = try await gateway.chat(withBot: "lena")
        XCTAssertEqual(thread, bots[0].chatID)

        // The next start of the app.
        let again = Gateway(vault: vault)
        let account = try await again.restore()
        XCTAssertEqual(account, .init(host: "127.0.0.1", hasFrontDoor: false))
        let count = try await again.chats().count
        XCTAssertEqual(count, chats.count)
    }

    func testExpiredCodeAndWrongAddress() async throws {
        await assertThrows(.linkExpired) { try await gateway.connect(link("expired-1"), pass: nil) }
        XCTAssertNil(vault.load())
        await assertThrows(.unreachable) { try await gateway.check(URL(string: "http://127.0.0.1:1")!, pass: nil) }
    }

    func testTwoDevicesAreSeparate() async throws {
        let other = Gateway(vault: MemoryVault())
        try await gateway.connect(link(), pass: nil)
        try await other.connect(link(), pass: nil)
        try await gateway.signOut()
        XCTAssertNil(vault.load())
        await assertThrows(.signedOut) { _ = try await gateway.chats() }
        let chats = try await other.chats()
        XCTAssertFalse(chats.isEmpty)
    }

    func testSignOutWithoutTheMacKeepsTheSignIn() async throws {
        try await gateway.connect(link(), pass: nil)
        try await control("down?seconds=30")
        await assertThrows(.unreachable) { try await gateway.signOut() }
        XCTAssertNotNil(vault.load())
        try await gateway.forget()
        XCTAssertNil(vault.load())
    }

    // MARK: Renewal

    func testManyCallsRenewOnce() async throws {
        try await gateway.connect(link(), pass: nil)
        let before = vault.load()
        try await control("expire-access")
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0..<12 { group.addTask { [gateway] in try await gateway.chats().count } }
            try await group.waitForAll()
        }
        let state = try await control("state")
        XCTAssertEqual(state["refresh"].int, 1)
        XCTAssertNotEqual(vault.load()?.refresh, before?.refresh)
        XCTAssertEqual(vault.saves, 2)
    }

    func testRenewsBeforeTheAccessRunsOut() async throws {
        let first = Gateway(vault: MemoryVault())
        try await first.connect(link(), pass: nil)
        try await control("age-access")
        try await gateway.connect(link(), pass: nil)
        _ = try await gateway.chats()
        let state = try await control("state")
        XCTAssertEqual(state["refresh"].int, 1)
    }

    func testLostRenewalAnswerIsAskedForAgain() async throws {
        try await gateway.connect(link(), pass: nil)
        try await control("expire-access")
        try await control("lose-refresh")
        _ = try await gateway.chats()
        let state = try await control("state")
        XCTAssertGreaterThanOrEqual(state["refresh"].int ?? 0, 2)
        XCTAssertEqual(state["devices"].int, 1)
    }

    func testEndedSignIn() async throws {
        try await gateway.connect(link(), pass: nil)
        try await control("revoke")
        await assertThrows(.signedOut) { _ = try await gateway.chats() }
    }

    func testFilesOnTheMac() async throws {
        try await gateway.connect(link(), pass: nil)
        func kind(_ path: String) async throws -> (Gateway.PathKind, FilePath) { try await gateway.kind(of: XCTUnwrap(FilePath(path))) }
        let (found, swift) = try await kind("/Users/alex/site/Recipe.swift:4")
        XCTAssertEqual(found, .file)
        XCTAssertEqual(swift.line, 4)
        let folder = try await kind("/Users/alex/site/notes").0, gone = try await kind("/Users/alex/site/gone.md").0
        XCTAssertEqual(folder, .folder)
        XCTAssertEqual(gone, .missing)
        let text = try await gateway.text(of: swift)
        XCTAssertTrue(try XCTUnwrap(text).text.contains("struct Recipe"))
        let zip = FilePath(path: "/Users/alex/site/backup.zip")
        let none = try await gateway.text(of: zip)
        XCTAssertNil(none, "not text")
        let data = try await gateway.original(of: zip)
        XCTAssertEqual(data.prefix(2), Data("PK".utf8))
        await assertThrows(.refused(status: 403, code: "", message: "file content is not a recognized format")) { _ = try await self.gateway.picture(at: zip) }
        let picture = try await gateway.picture(at: FilePath(path: "/Users/alex/site/shots/light.png"))
        XCTAssertNotNil(UIImage(data: picture))
    }

    // MARK: Front door

    func testFrontDoorFirstThenTheLink() async throws {
        let link = try link(host: "localhost")
        await assertThrows(.frontDoor) { try await gateway.check(link.base, pass: nil) }
        await assertThrows(.frontDoor) { try await gateway.connect(link, pass: nil) }
        let pass = try pass()
        try await gateway.check(link.base, pass: pass)
        await assertThrows(.linkExpired) { try await gateway.connect(self.link("expired-2", host: "localhost"), pass: pass) }
        try await gateway.connect(link, pass: pass)
        let account = await gateway.account
        XCTAssertEqual(account, .init(host: "localhost", hasFrontDoor: true))
        let file = try await gateway.upload(Data("hello".utf8), name: "a b(1).txt")
        XCTAssertTrue(file.path.hasSuffix("_a-b-1-.txt"))
        let data = try await gateway.original(of: FilePath(path: file.path))
        XCTAssertEqual(data, Data("hello".utf8))
    }

    func testExpiredFrontDoorCostsNothing() async throws {
        try await gateway.connect(link(host: "localhost"), pass: pass())
        let before = vault.load()
        try await control("expire-access")
        try await control("expire-door")
        await assertThrows(.frontDoor) { _ = try await gateway.chats() }
        await assertThrows(.frontDoor) { _ = try await gateway.send(.init(text: "Hi", attachments: []), to: "x") }
        let state = try await control("state")
        XCTAssertEqual(state["refresh"].int, 0, "the renewal never reached Kiro Crew")
        XCTAssertEqual(vault.load()?.refresh, before?.refresh)

        await gateway.renewFrontDoor(try pass())
        _ = try await gateway.chats()
        XCTAssertNotEqual(vault.load()?.refresh, before?.refresh)
        XCTAssertNotNil(vault.load()?.pass)
    }

    func testPassNeverGoesToAnotherHost() async throws {
        let pass = try pass()
        try await gateway.connect(link(), pass: nil)
        await gateway.renewFrontDoor(pass)
        XCTAssertNil(vault.load()?.pass)
    }

    /// Another server, seen from inside: what it is sent, and that a redirect is not followed.
    func testRedirectsAreNotFollowedAndOtherServersAreRecognised() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Stub.self]
        let vault = MemoryVault()
        let base = URL(string: "https://crew.example.com")!
        let cookies = ["mc_token_1", "mc_refresh_1", "CF_Authorization"]
            .map { HTTPCookie(properties: [.name: $0, .value: "v", .domain: "crew.example.com", .path: "/"])! }
        vault.save(DeviceSession(base: base, cookies: (cookies[0], cookies[1]), pass: FrontDoorPass(cookies: cookies, for: base)))
        let gateway = Gateway(vault: vault, configuration: configuration)
        _ = try await gateway.restore()

        Stub.answer = (302, ["Location": "https://elsewhere.example/steal"], "")
        await assertThrows(.frontDoor) { _ = try await gateway.chats() }
        await assertThrows(.frontDoor) { _ = try await gateway.upload(Data(), name: "a") }
        XCTAssertEqual(Set(Stub.requests.compactMap(\.url?.host)), ["crew.example.com"])
        XCTAssertNotNil(vault.load())

        Stub.answer = (200, ["Content-Type": "text/html"], "<html>Hello</html>")
        await assertThrows(.notKiroCrew) { try await gateway.check(base, pass: nil) }
        Stub.answer = (404, ["Content-Type": "application/json"], "[]")
        await assertThrows(.notKiroCrew) { try await gateway.check(URL(string: "https://other.example")!, pass: FrontDoorPass(cookies: cookies, for: base)) }
        XCTAssertNil(Stub.requests.last?.value(forHTTPHeaderField: "Cookie"), "nothing goes to another host")
    }

    // MARK: Trouble

    func testTunnelErrorIsNotAnUpdateNotice() async throws {
        try await gateway.connect(link(), pass: nil)
        try await control("down?seconds=30")
        await assertThrows(.unreachable) { _ = try await gateway.chats() }
        await assertThrows(.unconfirmed) { _ = try await gateway.send(.init(text: "Hi", attachments: []), to: "x") }
    }

    func testChangedServerIsReported() async throws {
        try await gateway.connect(link(), pass: nil)
        try await control("incompatible")
        await assertThrows(.incompatible("chats")) { _ = try await gateway.chats() }
    }

    func testLostSendAnswer() async throws {
        try await gateway.connect(link(), pass: nil)
        let chat = try await gateway.createChat()
        try await control("lose-send")
        await assertThrows(.unconfirmed) { _ = try await gateway.send(.init(text: "Only once", attachments: []), to: chat.id) }
        let state = try await control("state")
        XCTAssertEqual(state["user_messages"].array?.filter { $0.string == "Only once" }.count, 1)
    }

    // MARK: Live

    /// Plays one chat the way the app does and returns when `until` holds.
    private func play(_ chat: String, _ timeline: inout ChatTimeline, from live: inout AsyncStream<LiveSignal>.Iterator,
                      card: inout QuestionCard?, until: (ChatTimeline, QuestionCard?) -> Bool) async throws {
        let end = Date().addingTimeInterval(15)
        while !until(timeline, card) {
            guard Date() < end, let signal = await live.next() else { return XCTFail("waited too long") }
            switch signal {
            case .connected: timeline.markStale()
            case .event(.chat(id: chat, let event)): timeline.apply(event)
            case .event(.chats(let chats, _)): if let row = chats.first(where: { $0.id == chat }) { timeline.apply(row) }
            case .event(.question(let new)): card = new
            case .event(.questionResolved): card = nil
            default: break
            }
            if timeline.needsRead {
                let start = timeline.startRead()
                timeline.apply(try await gateway.page(of: chat), startedAt: start)
            }
        }
    }

    func testAWholeConversation() async throws {
        try await gateway.connect(link(), pass: nil)
        let chat = try await gateway.createChat().id
        var timeline = ChatTimeline()
        var card: QuestionCard?
        var live = gateway.live().makeAsyncIterator()

        func say(_ text: String) async throws {
            let message = ChatTimeline.Outgoing(text: text, attachments: [])
            timeline.add(message)
            _ = try await gateway.send(message, to: chat)
        }

        try await say("use tools please")
        try await play(chat, &timeline, from: &live, card: &card) { t, _ in !t.isRunning && t.items.count == 4 }
        guard case .steps(let steps) = timeline.items[2] else { return XCTFail("steps") }
        XCTAssertEqual(steps.count, 3)
        XCTAssertTrue(timeline.outgoing.isEmpty)

        for (decision, outcome) in [(Gateway.Decision.allowOnce, ChatMessage.Outcome.call), (.denyOnce, .refused)] {
            let before = timeline.items.count
            try await say("please allow")
            try await play(chat, &timeline, from: &live, card: &card) { t, _ in !t.approvals.isEmpty }
            let request = timeline.approvals[0]
            XCTAssertEqual(request.command, "npm install --save-dev prettier")
            try await gateway.decide(decision, on: request, in: chat)
            try await play(chat, &timeline, from: &live, card: &card) { t, _ in !t.isRunning && t.approvals.isEmpty && t.items.count >= before + 3 }
            guard case .steps(let steps) = timeline.items[timeline.items.count - 2] else { return XCTFail("steps") }
            XCTAssertEqual(steps.last?.outcome, outcome)
            do { try await gateway.decide(.allowOnce, on: request, in: chat); XCTFail("answered twice") } catch {
                XCTAssertEqual(error as? CrewError, .refused(status: 404, code: "approval_not_pending", message: "no pending approval"))
            }
        }

        try await say("a question")
        try await play(chat, &timeline, from: &live, card: &card) { _, c in c != nil }
        let asked = try XCTUnwrap(card)
        XCTAssertEqual(asked.questions.map(\.allowsSeveral), [false, true])
        let pending = try await gateway.questions()
        XCTAssertEqual(pending, [asked])
        try await gateway.answer(asked, ["Green", "Header, Footer"])
        try await play(chat, &timeline, from: &live, card: &card) { t, c in c == nil && !t.isRunning }
        guard case .message(let last) = timeline.items.last else { return XCTFail("reply") }
        XCTAssertEqual(last.text, "You chose: Green; Header, Footer.")

        try await say("slow please")
        try await play(chat, &timeline, from: &live, card: &card) { t, _ in t.streaming.count > 10 }
        try await gateway.stop(chat)
        try await play(chat, &timeline, from: &live, card: &card) { t, _ in !t.isRunning && t.streaming.isEmpty }
        let state = try await control("state")
        XCTAssertEqual(state["sends"].int, 5)
        XCTAssertEqual(state["ws_origin"].string, "http://127.0.0.1:5610")
    }

    func testLookOfTheMac() async throws {
        try await gateway.connect(link(), pass: nil)
        try await control("set-theme?color=custom-beach&mode=schedule&schedule_light=06:15")
        let look = try await gateway.look()
        XCTAssertEqual([look.color, look.mode, look.lightFrom], ["custom-beach", "schedule", "06:15"])
        let own = try await gateway.ownThemes()
        XCTAssertEqual(own.map(\.id), ["custom-beach"])
        XCTAssertEqual(own.first?.dark["--bg"], "#102a33")
    }

    func testSearchAndName() async throws {
        try await gateway.connect(link(), pass: nil)
        let chats = try await gateway.chats()
        let found = try await gateway.search("garden note 7")
        XCTAssertEqual(found, chats.filter { $0.title == "Plan the garden" }.map { "dashboard:" + $0.id })
        let name = try await gateway.macName()
        XCTAssertEqual(name, "Alex-Mac")
    }

    func testQuoteAndFileChangeArrive() async throws {
        try await gateway.connect(link(), pass: nil)
        let chat = try await gateway.createChat()
        let quoted = try XCTUnwrap(ChatMessage(JSON(text: #"{"role":"assistant","content":"The page is ready.","meta":{"mid":"m-1"}}"#)))
        _ = try await gateway.send(.init(text: "use tools", attachments: [], quote: Quote(quoted, author: "Kiro Crew")), to: chat.id)
        var page = try await gateway.page(of: chat.id)
        for _ in 0..<60 where page.isRunning || page.messages.count < 5 {
            try await Task.sleep(for: .milliseconds(200))
            page = try await gateway.page(of: chat.id)
        }
        let sent = try XCTUnwrap(page.messages.first { $0.role == .user })
        XCTAssertEqual(sent.text, "use tools")
        XCTAssertEqual(sent.quote?.text, "The page is ready.")
        XCTAssertEqual(sent.quote?.messageID, "m-1")
        XCTAssertEqual(page.messages.flatMap(\.changes).map(\.name), ["recipes.css"])
    }

    func testLiveConnectionComesBackWithoutLosingOrDoubling() async throws {
        try await gateway.connect(link(), pass: nil)
        let chat = try await gateway.createChat().id
        var timeline = ChatTimeline()
        var card: QuestionCard?
        var live = gateway.live().makeAsyncIterator()
        _ = try await gateway.send(.init(text: "slow", attachments: []), to: chat)
        try await play(chat, &timeline, from: &live, card: &card) { t, _ in t.streaming.count > 10 }
        try await control("drop")
        let seen = timeline.streaming.count
        try await play(chat, &timeline, from: &live, card: &card) { t, _ in t.streaming.count > seen + 30 }
        let sentence = "This is a long answer that takes its time. "
        XCTAssertTrue(String(repeating: sentence, count: 40).hasPrefix(timeline.streaming), timeline.streaming)
        try await gateway.stop(chat)
    }

    func testLiveStopsForTheFrontDoorAndForSignOut() async throws {
        for (host, action, reason) in [("localhost", "expire-door", CrewError.frontDoor), ("127.0.0.1", "revoke", .signedOut)] {
            let gateway = Gateway(vault: MemoryVault())
            try await gateway.connect(link(host: host), pass: host == "localhost" ? pass() : nil)
            var last: CrewError?
            for await signal in gateway.live() {
                if case .connected = signal { try await control(action) }
                if case .lost(let error) = signal { last = error }
            }
            XCTAssertEqual(last, reason)
        }
    }

    func testKeychain() throws {
        let vault = KeychainVault(service: "com.example.mycrew.tests")
        try vault.clear()
        XCTAssertNil(try vault.load())
        let cookies = ["mc_token_1", "mc_refresh_1"].map { HTTPCookie(properties: [.name: $0, .value: "v", .domain: "a.example", .path: "/"])! }
        var session = DeviceSession(base: URL(string: "https://a.example")!, cookies: (cookies[0], cookies[1]), pass: nil)
        try vault.save(session)
        session.access = "w"
        try vault.save(session)
        XCTAssertEqual(try vault.load(), session)
        try vault.clear()
        XCTAssertNil(try vault.load())
    }
}

/// Answers every request itself and notes it.
private final class Stub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answer: (Int, [String: String], String) = (200, [:], "")
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.requests.append(request)
        let (status, headers, body) = Self.answer
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers) else { return }
        if (300..<400).contains(status), let next = headers["Location"].flatMap(URL.init) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
