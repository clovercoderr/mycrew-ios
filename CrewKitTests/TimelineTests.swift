import XCTest
@testable import CrewKit

/// No message may be lost or doubled, whatever order reads and live events arrive in.
final class TimelineTests: XCTestCase {
    private func row(_ role: String, _ text: String, _ mid: String, _ more: String = "") -> String {
        #"{"role":"\#(role)","content":"\#(text)","meta":{"mid":"\#(mid)"\#(more)}}"#
    }

    private func page(_ rows: [String], running: Bool = false, more: String = "") throws -> ChatPage {
        try ChatPage(json(#"{"key":"c","running":\#(running),"messages":[\#(rows.joined(separator: ","))]\#(more)}"#))
    }

    private func message(_ role: String, _ text: String, _ mid: String, _ more: String = "") -> ChatEvent {
        .message(ChatMessage(json(row(role, text, mid, more)))!)
    }

    private func read(_ timeline: inout ChatTimeline, _ page: ChatPage) {
        let start = timeline.startRead()
        timeline.apply(page, startedAt: start)
    }

    private func texts(_ timeline: ChatTimeline) -> [String] {
        timeline.items.map { item in
            switch item {
            case .message(let message): message.text
            case .steps(let steps): "\(steps.count) steps"
            }
        } + (timeline.streaming.isEmpty ? [] : [timeline.streaming])
    }

    func testStreamedReplyBecomesOneMessage() throws {
        for segmentFirst in [true, false] {
            var timeline = ChatTimeline()
            read(&timeline, try page([row("user", "Hi", "m1")], running: true))
            timeline.apply(.chunk(text: "Hello ", seq: 1, gen: "g"))
            timeline.apply(.chunk(text: "you", seq: 2, gen: "g"))
            XCTAssertEqual(texts(timeline), ["Hi", "Hello you"])
            if segmentFirst { timeline.apply(.segment) }
            timeline.apply(message("assistant", "Hello you", "m2"))
            if !segmentFirst { timeline.apply(.segment) }
            XCTAssertEqual(texts(timeline), ["Hi", "Hello you"])
            timeline.apply(.done)
            XCTAssertTrue(timeline.needsRead)
            XCTAssertFalse(timeline.isRunning)
            read(&timeline, try page([row("user", "Hi", "m1"), row("assistant", "Hello you", "m2")]))
            XCTAssertEqual(texts(timeline), ["Hi", "Hello you"])
        }
    }

    func testRepeatedAndLatePiecesAreDropped() throws {
        var timeline = ChatTimeline()
        read(&timeline, try page([row("user", "Hi", "m1"), #"{"role":"streaming","content":"One two ","seq":2,"gen":"g"}"#], running: true))
        timeline.apply(.chunk(text: "two ", seq: 2, gen: "g"))
        timeline.apply(.chunk(text: "three", seq: 3, gen: "g"))
        timeline.apply(.chunk(text: "three", seq: 3, gen: "g"))
        XCTAssertEqual(timeline.streaming, "One two three")
        XCTAssertFalse(timeline.needsRead)
        timeline.apply(.chunk(text: "five", seq: 5, gen: "g"))
        XCTAssertTrue(timeline.needsRead, "a gap needs another read")
    }

    func testPiecesThatArriveDuringARead() throws {
        var timeline = ChatTimeline()
        timeline.apply(.chunk(text: "a", seq: 1, gen: "g"))
        let start = timeline.startRead()
        timeline.apply(.chunk(text: "b", seq: 2, gen: "g"))
        timeline.apply(.chunk(text: "c", seq: 3, gen: "g"))
        // The server answered after piece 2.
        timeline.apply(try page([#"{"role":"streaming","content":"ab","seq":2,"gen":"g"}"#], running: true), startedAt: start)
        XCTAssertEqual(timeline.streaming, "abc")
    }

    func testMessageThatArrivesDuringAReadStays() throws {
        var timeline = ChatTimeline()
        read(&timeline, try page([row("user", "One", "m1")]))
        let start = timeline.startRead()
        timeline.apply(message("user", "Two", "m2"))
        timeline.apply(try page([row("user", "One", "m1")]), startedAt: start)
        XCTAssertEqual(texts(timeline), ["One", "Two"])
    }

    func testAfterAGapTheReadFillsIn() throws {
        var timeline = ChatTimeline()
        read(&timeline, try page([row("user", "Hi", "m1")], running: true))
        timeline.apply(.chunk(text: "Half a re", seq: 1, gen: "g"))
        timeline.markStale()
        read(&timeline, try page([row("user", "Hi", "m1"), row("assistant", "Half a reply, and the rest", "m2"), row("user", "Next", "m3")]))
        XCTAssertEqual(texts(timeline), ["Hi", "Half a reply, and the rest", "Next"])
        XCTAssertFalse(timeline.isRunning)
    }

    func testAMessageDeletedOnTheMacGoes() throws {
        var timeline = ChatTimeline()
        read(&timeline, try page([row("user", "One", "m1"), row("user", "Two", "m2")]))
        read(&timeline, try page([row("user", "One", "m1")]))
        XCTAssertEqual(texts(timeline), ["One"])
    }

    func testToolStepsFold() throws {
        var timeline = ChatTimeline()
        read(&timeline, try page([row("user", "Go", "m1")], running: true))
        timeline.apply(.chunk(text: "First I look.", seq: 1, gen: "g"))
        timeline.apply(.step(callID: "t1", title: "ls", purpose: "List", input: #"{"command": "ls -a"}"#))
        timeline.apply(.stepOutput(callID: "t1", output: "a"))
        timeline.apply(.step(callID: "t2", title: "cat a", purpose: nil, input: "cat a"))
        XCTAssertEqual(texts(timeline), ["Go", "First I look.", "2 steps"])
        guard case .steps(let running) = timeline.items[2] else { return XCTFail("steps") }
        XCTAssertEqual(running[0].input, "ls -a")
        read(&timeline, try page([
            row("user", "Go", "m1"), row("assistant", "First I look.", "m2"),
            row("tool", "Tool: ls", "m3", #","tool_call_id":"t1","purpose":"List","output":"a""#),
            row("tool", "Tool: cat a", "m4", #","tool_call_id":"t2""#), row("tool", "Refused: cat a (rejected)", "m5", #","tool_call_id":"t2""#),
            row("assistant", "Done", "m6"),
        ]))
        XCTAssertEqual(texts(timeline), ["Go", "First I look.", "2 steps", "Done"])
        guard case .steps(let steps) = timeline.items[2] else { return XCTFail("steps") }
        XCTAssertEqual(steps.map(\.outcome), [.call, .refused])
        XCTAssertEqual(steps[0].output, "a")
    }

    func testOlderPagesStay() throws {
        var timeline = ChatTimeline()
        read(&timeline, try page([row("user", "3", "m3"), row("user", "4", "m4")], more: #","has_more":true,"next_before":2"#))
        XCTAssertEqual(timeline.olderCursor, 2)
        timeline.applyOlder(try page([row("user", "1", "m1"), row("user", "2", "m2"), row("user", "3", "m3")], more: #","has_more":false"#))
        XCTAssertEqual(texts(timeline), ["1", "2", "3", "4"])
        read(&timeline, try page([row("user", "3", "m3"), row("user", "4", "m4"), row("user", "5", "m5")], more: #","has_more":true,"next_before":2"#))
        XCTAssertEqual(texts(timeline), ["1", "2", "3", "4", "5"])
        XCTAssertFalse(timeline.hasOlder)
        // So much happened that nothing joins up: start again from the newest page.
        read(&timeline, try page([row("user", "90", "m90")], more: #","has_more":true,"next_before":89"#))
        XCTAssertEqual(texts(timeline), ["90"])
        XCTAssertEqual(timeline.olderCursor, 89)
    }

    func testSentMessageIsShownOnceAndNeverResentBlindly() throws {
        var timeline = ChatTimeline()
        read(&timeline, try page([]))
        timeline.add(.init(id: "s1", text: "Hi", attachments: []))
        timeline.apply(message("user", "Hi", "m1", #","sendId":"s1""#))
        XCTAssertTrue(timeline.outgoing.isEmpty)
        XCTAssertEqual(texts(timeline), ["Hi"])

        // The answer was lost, but the message had arrived.
        timeline.add(.init(id: "s2", text: "Again", attachments: []))
        timeline.mark("s2", .unconfirmed)
        XCTAssertTrue(timeline.needsRead)
        read(&timeline, try page([row("user", "Hi", "m1"), row("user", "Again", "m2", #","sendId":"s2""#)]))
        XCTAssertTrue(timeline.outgoing.isEmpty)

        // Lost for real: only now may the person send it again. A read from before does not count.
        let early = timeline.startRead()
        timeline.add(.init(id: "s3", text: "Third", attachments: []))
        timeline.mark("s3", .unconfirmed)
        timeline.apply(try page([row("user", "Hi", "m1")]), startedAt: early)
        XCTAssertEqual(timeline.outgoing.map(\.state), [.unconfirmed])
        read(&timeline, try page([row("user", "Hi", "m1")]))
        XCTAssertEqual(timeline.outgoing.map(\.state), [.failed])
    }

    func testQueuedMessage() throws {
        var timeline = ChatTimeline()
        timeline.add(.init(id: "s1", text: "Later", attachments: []))
        read(&timeline, try page([], running: true, more: #","queue":[{"id":"q","content":"Later","meta":{"sendId":"s1"}}]"#))
        XCTAssertEqual(timeline.outgoing.map(\.state), [.queued])
    }

    func testApprovalAppearsByReadAndGoesByEvent() throws {
        var timeline = ChatTimeline()
        read(&timeline, try page([], running: true))
        timeline.apply(ChatSummary(json(#"{"key":"c","running":true,"pending_approval":true}"#))!)
        XCTAssertTrue(timeline.needsRead)
        read(&timeline, try page([#"{"role":"permission","content":"ls","meta":{"mid":"m1"},"cls":"{\"request_id\":\"r1\"}"}"#], running: true))
        XCTAssertEqual(timeline.approvals.map(\.id), ["r1"])
        XCTAssertTrue(timeline.items.isEmpty)
        timeline.apply(.approvalResolved("r1"))
        XCTAssertTrue(timeline.approvals.isEmpty)
    }

    func testAChatThatNoLongerMakesSenseIsReported() {
        for text in ["{}", #"{"key":"c"}"#, #"{"key":"c","messages":[{"text":"no role"}]}"#] {
            XCTAssertThrowsError(try ChatPage(json(text))) {
                guard case .incompatible = $0 as? CrewError else { return XCTFail(text) }
            }
        }
    }
}
