import XCTest
@testable import CrewKit

/// Against a real Kiro Crew, for use after an update of it. Skipped unless a fresh sign-in link is handed over:
/// `TEST_RUNNER_MYCREW_LINK=<link> xcodebuild test … -only-testing:CrewKitTests/RealGatewayTests`
/// Use a test gateway with its own data folder: this creates a chat and signs in one more device.
final class RealGatewayTests: XCTestCase {
    func testEverythingButTheAgent() async throws {
        guard let text = ProcessInfo.processInfo.environment["MYCREW_LINK"] else { throw XCTSkip("no link given") }
        let link = try CrewLink(text)
        let vault = MemoryVault()
        let gateway = Gateway(vault: vault)
        try await gateway.check(link.base, pass: nil)
        try await gateway.connect(link, pass: nil)

        let version = try await gateway.version()
        XCTAssertNotEqual(Compatibility.of(version), .tooOld(version))
        _ = try await gateway.chats()
        _ = try await gateway.bots()
        _ = try await gateway.questions()
        print("LOOK:", try await gateway.look(), try await gateway.ownThemes().map(\.id))
        let name = try await gateway.macName()
        XCTAssertNotNil(name)

        // A renewal: this device's access is made to look used up.
        var old = try XCTUnwrap(vault.load())
        old.accessExpires = .distantPast
        vault.save(old)
        let again = Gateway(vault: vault)
        _ = try await again.restore()
        _ = try await again.chats()
        XCTAssertNotEqual(vault.load()?.refresh, old.refresh)

        let chat = try await again.createChat().id
        let data = Data("hello".utf8)
        let file = try await again.upload(data, name: "MyCrew test.txt")
        let path = FilePath(path: file.path)
        let kind = try await again.kind(of: path).0, folder = try await again.kind(of: FilePath(path: path.folder)).0
        let gone = try await again.kind(of: FilePath(path: path.path + "-gone")).0
        XCTAssertEqual([kind, folder, gone], [.file, .folder, .missing])
        let read = try await again.text(of: path)
        XCTAssertEqual(read?.text, "hello")
        let back = try await again.original(of: path)
        XCTAssertEqual(back, data)
        // A picture comes back as it was sent; anything else is refused by that route.
        let dot = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        let picture = try await again.upload(dot, name: "dot.png")
        let same = try await again.picture(at: FilePath(path: picture.path))
        XCTAssertEqual(same, dot)
        do { _ = try await again.picture(at: path); XCTFail("text as a picture") } catch CrewError.refused(let status, _, _) { XCTAssertEqual(status, 403) }

        // The message arrives and the turn ends, with a reply or with the server's reason.
        var timeline = ChatTimeline()
        let quote = Quote(ChatMessage(id: "m-elsewhere", role: .assistant, text: "Shall I go on?\nIt is quick."), author: "Kiro Crew")
        let message = ChatTimeline.Outgoing(text: "MyCrew test: answer with OK", attachments: [file], quote: quote)
        let end = Date().addingTimeInterval(90)
        for await signal in again.live() {
            guard Date() < end else { XCTFail("waited too long"); break }
            switch signal {
            case .connected:
                timeline.add(message)
                _ = try await again.send(message, to: chat)
                timeline.markStale()
            case .event(.chat(id: chat, let event)): timeline.apply(event)
            case .event(.chats(let rows, _)): if let row = rows.first(where: { $0.id == chat }) { timeline.apply(row) }
            case .lost(let error): XCTFail("lost: \(error)")
            default: break
            }
            if timeline.needsRead {
                let start = timeline.startRead()
                timeline.apply(try await again.page(of: chat), startedAt: start)
            }
            if timeline.outgoing.isEmpty, !timeline.isRunning, timeline.items.count >= 2 { break }
        }
        guard case .message(let own)? = timeline.items.first else { return XCTFail("own message") }
        XCTAssertEqual(own.text, message.text)
        XCTAssertEqual(own.attachments.map(\.path), [file.path])
        XCTAssertEqual(own.quote?.text, quote.text, "the server kept the quote")
        XCTAssertNotNil(own.date)
        let found = try await again.search("MyCrew test: answer")
        XCTAssertTrue(found.contains { $0.hasSuffix(chat) }, "\(found) \(chat)")
        print("LAST ITEM:", timeline.items.last.map { "\($0)".prefix(300) } ?? "")

        try await again.stop(chat)
        // Somebody who copied the sign-in must not get in with it afterwards. An access from before the last renewal
        // is not ended by the server; it runs out by itself, and the app keeps none.
        let copied = MemoryVault()
        copied.save(try XCTUnwrap(vault.load()))
        try await again.signOut()
        XCTAssertNil(vault.load())
        let thief = Gateway(vault: copied)
        _ = try await thief.restore()
        do { _ = try await thief.chats(); XCTFail("still signed in") } catch { XCTAssertEqual(error as? CrewError, .signedOut) }
    }
}
