import XCTest
@testable import CrewKit

func json(_ text: String) -> JSON { JSON(text: text) }

final class ModelTests: XCTestCase {
    func testLinkAcceptsAnyHTTPSAddress() throws {
        for (text, base) in [
            ("https://mac.tail1234.ts.net/?token=abc.def", "https://mac.tail1234.ts.net"),
            ("https://crew.example.com?token=abc", "https://crew.example.com"),
            (" https://Crew.Example.com:8443/?x=1&token=abc \n", "https://crew.example.com:8443"),
        ] {
            XCTAssertEqual(try CrewLink(text, allowLoopback: false).base.absoluteString, base)
        }
    }

    func testLinkRefusesEverythingElse() {
        let bad: [(String, Bool, CrewLink.Problem)] = [
            ("http://crew.example.com/?token=abc", true, .needsHTTPS),
            ("http://127.0.0.1:5476/?token=abc", false, .needsHTTPS),
            ("http://127.0.0.1.example.com/?token=abc", true, .needsHTTPS),
            ("https://crew.example.com/", false, .notALink),
            ("https://crew.example.com/?token=", false, .notALink),
            ("https://user:pw@crew.example.com/?token=abc", false, .notALink),
            ("https://crew.example.com/other?token=abc", false, .notALink),
            ("WIFI:S:home;;", false, .notALink),
            ("", false, .notALink),
        ]
        for (text, loopback, problem) in bad {
            XCTAssertThrowsError(try CrewLink(text, allowLoopback: loopback), text) { XCTAssertEqual($0 as? CrewLink.Problem, problem, text) }
        }
        XCTAssertNoThrow(try CrewLink("http://127.0.0.1:5476/?token=abc", allowLoopback: true))
    }

    func testSecretsNeverDescribeThemselves() throws {
        let link = try CrewLink("https://crew.example.com/?token=very-secret", allowLoopback: false)
        let cookies = [("mc_token_1", "very-secret"), ("mc_refresh_1", "very-secret"), ("CF_Authorization", "very-secret")].map(cookie)
        let pass = try XCTUnwrap(FrontDoorPass(cookies: cookies, for: link.base))
        let session = DeviceSession(base: link.base, cookies: (cookies[0], cookies[1]), pass: pass)
        for value in [link, pass, session] as [Any] {
            var dumped = ""
            dump(value, to: &dumped)
            XCTAssertFalse("\(value) \(String(reflecting: value)) \(dumped)".contains("very-secret"))
        }
    }

    func testFrontDoorPassTakesOnlyTheHostsOwnCookies() throws {
        let base = try XCTUnwrap(URL(string: "https://crew.example.com"))
        let cookies = [
            cookie("CF_Authorization", "a"), cookie("CF_Binding", "b"), cookie("mc_token_443", "never"),
            cookie("CF_Authorization", "team", domain: "team.cloudflareaccess.com"), cookie("other", "x", domain: ".example.com"),
        ]
        XCTAssertEqual(FrontDoorPass(cookies: cookies, for: base)?.cookies, ["CF_Authorization": "a", "CF_Binding": "b"])
        XCTAssertNil(FrontDoorPass(cookies: [cookies[3]], for: base))
    }

    private func cookie(_ name: String, _ value: String) -> HTTPCookie { cookie(name, value, domain: "crew.example.com") }
    private func cookie(_ name: String, _ value: String, domain: String) -> HTTPCookie {
        HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: "/"])!
    }

    func testModelsIgnoreUnknownAndMissingFields() throws {
        let chat = try XCTUnwrap(ChatSummary(json(#"{"key":"c1","running":"1","new":{"deep":[1]},"options":["A",{"label":"B"}],"title":null}"#)))
        XCTAssertEqual(chat.state, .running)
        XCTAssertEqual(chat.options, ["A", "B"])
        XCTAssertEqual(chat.title, "")
        XCTAssertNil(ChatSummary(json(#"{"title":"no key"}"#)))
        XCTAssertNil(Bot(json(#"{"name":"no slug"}"#)))
        XCTAssertEqual(ChatMessage(json(#"{"role":"from_the_future","content":"x"}"#))?.role, .other("from_the_future"))
    }

    func testStateOrder() throws {
        func state(_ fields: String) throws -> ChatSummary.State { try XCTUnwrap(ChatSummary(json("{\"key\":\"c\",\(fields)}"))).state }
        XCTAssertEqual(try state(#""running":true,"pending_approval":true"#), .waiting)
        XCTAssertEqual(try state(#""running":true,"needs_input":true"#), .waiting)
        XCTAssertEqual(try state(#""running":true,"unread_failed":true"#), .running)
        XCTAssertEqual(try state(#""unread_failed":true"#), .failed)
        XCTAssertEqual(try state(#""running":false"#), .done)
    }

    /// The person's list leaves out what conductors and bots opened, as the web page does.
    func testWorkersStayOutOfTheList() throws {
        func row(_ key: String, _ fields: String = #""running":false"#) throws -> ChatSummary { try XCTUnwrap(ChatSummary(json("{\"key\":\"\(key)\",\(fields)}"))) }
        let rows = [
            try row("plain"), try row("boss", #""crew_mode_root":true"#),
            try row("w1", #""crew_root":"boss""#), try row("w2", #""crew_root":"boss","pending_approval":true"#),
            try row("left", #""crew_root":"closed""#), try row("child", #""created_by":"plain""#),
            try row("member-a", #""bot_sessions_listed":false"#), try row("a1", #""mate_root":"member-a","needs_input":true"#),
            try row("member-b", #""bot_sessions_listed":true"#), try row("b1", #""mate_root":"member-b""#),
            try row("gone", #""mate_root":"member-closed""#),
            try row("slack", #""slack_list_hidden":true"#), try row("slack2", #""slack_list_hidden":true,"needs_input":true"#),
        ]
        let shown = rows.sessions(botChats: ["member-a", "member-b"])
        XCTAssertEqual(shown.map(\.id), ["plain", "boss", "left", "child", "b1", "gone", "slack2"])
        XCTAssertEqual(shown.first { $0.id == "boss" }?.needsApproval, true, "the conductor's row says what its worker waits for")
        XCTAssertEqual(shown.first { $0.id == "plain" }?.state, .done)
        XCTAssertTrue(rows.sessions(botChats: [], open: "slack").contains { $0.id == "slack" })
        XCTAssertEqual(rows.withWorkers(rows[6]).state, .waiting, "a bot's row too")
        XCTAssertEqual(rows.workers(of: "boss").map(\.id), ["w1", "w2"])
        XCTAssertEqual(shown.first { $0.id == "boss" }?.asking, 1)
        XCTAssertEqual(shown.first { $0.id == "boss" }?.helping, 0)
        XCTAssertNil(rows[5].owner, "a chat opened by an ordinary one stays an ordinary one")
    }

    /// Who needs the person comes first, then what moves; the finished ones are only counted. Live news corrects the list.
    func testCrew() throws {
        let crew = try Crew(json("""
            {"root":"boss","closed_omitted":2,"workers":[
            {"key":"idle","group":"waiting"},{"key":"old","group":"working","last_activity":"2026-01-01T10:00:00Z"},
            {"key":"new","group":"working","last_activity":"2026-01-01T11:00:00Z","title":"T","summary":"S"},{"key":"over","group":"done"},
            {"key":"asks","group":"approval"},{"key":"far","group":"with_conductor","remote_crew":"Mini"},{"key":"odd","group":"from_the_future"},{"title":"no key"}]}
            """))
        XCTAssertEqual(crew.active.map(\.id), ["asks", "new", "old", "far", "idle", "odd"])
        XCTAssertEqual(crew.finished, 3)
        XCTAssertEqual(crew.active[3].computer, "Mini")

        func row(_ key: String, _ fields: String) throws -> ChatSummary { try XCTUnwrap(ChatSummary(json("{\"key\":\"\(key)\",\"crew_root\":\"boss\",\(fields)}"))) }
        let live = try [row("old", #""pending_approval":true"#), row("new", #""interrupted":true"#), row("fresh", #""running":true"#), row("over", #""running":false"#),
                        row("asks", #""needs_input":true"#)].crew(of: "boss")
        XCTAssertEqual(live.active.map(\.state), [.approval, .working, .withConductor, .interrupted, .waiting])
        let now = crew.with(live: live)
        XCTAssertEqual(now.active.map(\.id), ["old", "fresh", "asks", "far", "new", "idle", "odd"])
        XCTAssertEqual(now.active.first { $0.id == "new" }?.summary, "S")
        XCTAssertEqual(now.finished, 3)
        XCTAssertThrowsError(try Crew(json("[]")))
    }

    func testAListKeptByAnOlderVersionCanStillBeRead() throws {
        let row = try XCTUnwrap(ChatSummary(json(#"{"key":"c","title":"T","crew_root":"b"}"#)))
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        for field in ["conductor", "bot", "listsWorkers", "isHidden", "isInterrupted", "asking", "helping"] { old[field] = nil }
        XCTAssertEqual(try JSONDecoder().decode(ChatSummary.self, from: JSONSerialization.data(withJSONObject: old)).title, "T")
    }

    func testEventsNeverFail() {
        for text in ["", "null", "[]", "{}", #"{"type":"slots","data":7}"#, #"{"type":"chat_chunk"}"#, #"{"type":"later","data":{"slot":"c"}}"#] {
            guard case .unknown = LiveEvent(json(text)) else { return XCTFail(text) }
        }
        guard case .chats(let chats, isPartial: true) = LiveEvent(json(#"{"type":"slots","slotsPartial":true,"data":[{"key":"a"},{"bad":1}]}"#))
        else { return XCTFail("slots") }
        XCTAssertEqual(chats.map(\.id), ["a"])
    }

    func testApprovalShowsTheWholeCommand() throws {
        let row = #"{"role":"permission","content":"Short title","meta":{"mid":"m1"},"cls":"{\"request_id\":\"r1\",\"tool_input\":\"{\\\"command\\\":\\\"rm -r build && make\\\"}\"}"}"#
        let approval = try XCTUnwrap(ChatMessage(json(row))?.approval)
        XCTAssertEqual(approval.command, "rm -r build && make")
        XCTAssertNil(approval.purpose)
        XCTAssertEqual(approval.rowID, "m1")
        XCTAssertFalse(approval.isResolved)
        let done = #"{"role":"permission","content":"t","cls":"{\"request_id\":\"r1\",\"resolved\":\"approved\",\"tool_input\":{\"path\":\"/tmp/a\"}}"}"#
        let resolved = try XCTUnwrap(ChatMessage(json(done))?.approval)
        XCTAssertTrue(resolved.isResolved)
        XCTAssertTrue(resolved.command.contains("/tmp/a"))
    }

    func testToolLeadsInBothSpellings() {
        XCTAssertTrue(ChatMessage.splitLead("Tool: ls") == (.call, "ls"))
        XCTAssertTrue(ChatMessage.splitLead("\u{1F527} ls") == (.call, "ls"))
        XCTAssertTrue(ChatMessage.splitLead("Refused: ls (rejected)") == (.refused, "ls (rejected)"))
    }

    func testAttachmentsThereAndBack() {
        let image = Attachment(path: "/up/0123456789abcdef0123456789abcdef_cat.png", name: "cat.png")
        let file = Attachment(path: "/up/0123456789abcdef0123456789abcdef_note.txt", name: "note.txt")
        let (text, files) = Attachment.compose("Look at this", [file, image])
        XCTAssertEqual(files, [file.path])
        XCTAssertEqual(text, "Look at this\n![cat.png](\(image.path))\n[attached_file 1] \(file.path)")
        let back = Attachment.split(text)
        XCTAssertEqual(back.text, "Look at this")
        XCTAssertEqual(back.attachments, [image, file])
        XCTAssertEqual(Attachment.split("A [link](https://example.com) stays").attachments, [])
    }

    func testQuestionCard() throws {
        let card = try XCTUnwrap(QuestionCard(json(#"{"card_id":"q","slot":"c","questions":[{"question":"One?","options":[{"label":"A"}]},{"question":"Two?","multiSelect":true}]}"#)))
        XCTAssertFalse(card.isBlocking)
        XCTAssertEqual(card.message(["A", "B, C"]), "One?\nA\n\nTwo?\nB, C")
        XCTAssertNil(QuestionCard(json(#"{"ask_id":"q","slot":"c","questions":[]}"#)))
    }

    func testVersions() {
        XCTAssertEqual(Compatibility.of("0.17.0"), .tested)
        XCTAssertEqual(Compatibility.of("0.17.1"), .newer("0.17.1"))
        XCTAssertEqual(Compatibility.of("0.100.0"), .newer("0.100.0"))
        XCTAssertEqual(Compatibility.of("0.9.9"), .tooOld("0.9.9"))
    }

    func testPathsAreEscaped() {
        XCTAssertEqual(Contract.Route.chat.path("a/../b?c"), "/api/chat/slots/a%2F..%2Fb%3Fc")
        XCTAssertEqual(Contract.Route.stop.path("c-1"), "/api/chat/slots/c-1/stop")
    }
}
