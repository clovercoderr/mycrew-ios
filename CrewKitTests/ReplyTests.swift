import CrewKit
import XCTest
@testable import MyCrew

final class ReplyTests: XCTestCase {
    private func blocks(_ text: String, isOwn: Bool = false) -> [Markdown.Block] { Markdown(text, isOwn: isOwn).blocks }

    /// A short way to write down what was understood.
    private func outline(_ blocks: [Markdown.Block]) -> String {
        blocks.map { block in
            switch block {
            case .text(let text): return "p(\(words(text)))"
            case .heading(let level, let text): return "h\(level)(\(words(text)))"
            case .code(let name, let code): return "code \(name)(\(code))"
            case .rule: return "rule"
            case .picture(let file, let label): return "picture \(file.path)(\(label))"
            case .quote(let inside): return "quote[\(outline(inside))]"
            case .table(let table): return "table\(table.sides)[" + table.rows.map { $0.map(words).joined(separator: "|") }.joined(separator: "/") + "]"
            case .list(let items):
                return "list[" + items.map { item in
                    let mark = switch item.mark { case .bullet: "•"; case .number(let number): "\(number)."; case .task(let isDone): isDone ? "☑" : "☐" }
                    return mark + outline(item.blocks)
                }.joined(separator: " ") + "]"
            }
        }.joined(separator: " ")
    }

    private func words(_ text: AttributedString) -> String { String(text.characters) }

    private func marks(_ text: String) -> [String: UInt] {
        guard case .text(let text)? = blocks(text).first else { return [:] }
        return text.runs.reduce(into: [:]) { $0[String(text[$1.range].characters)] = $1.inlinePresentationIntent?.rawValue ?? 0 }
    }

    // MARK: Blocks

    func testTable() {
        XCTAssertEqual(outline(blocks("Before\n\n| A | B | C |\n|:--|:-:|--:|\n| **x** | `a\\|b` | |\n| y | z | 3 |\n\nAfter")),
                       "p(Before) table[MyCrew.Markdown.Table.Side.left, MyCrew.Markdown.Table.Side.center, MyCrew.Markdown.Table.Side.right][A|B|C/x|a|b|/y|z|3] p(After)")
    }

    func testListsAndTasks() {
        XCTAssertEqual(outline(blocks("1. one\n   - in\n     - deep\n2. two\n\n- [x] done\n- [ ] open\n- [link](https://example.com) stays")),
                       "list[1.p(one) list[•p(in) list[•p(deep)]] 2.p(two)] list[☑p(done) ☐p(open) •p(link stays)]")
        XCTAssertEqual(outline(blocks("7) seven\n8) eight")), "list[7.p(seven) 8.p(eight)]")
    }

    func testQuotesRulesHeadingsCode() {
        XCTAssertEqual(outline(blocks("# One\n\n> a\n>\n> - b\n> > c\n\n---\n\n```swift\nlet a = 1\n\n# no heading\n```\n\n###### Six")),
                       "h1(One) quote[p(a) list[•p(b)] quote[p(c)]] rule code swift(let a = 1\n\n# no heading) h6(Six)")
    }

    func testLoneSignsStayText() {
        XCTAssertEqual(outline(blocks("#")), "p(#)")
        XCTAssertEqual(outline(blocks("Text\n-")), "p(Text -)")
        XCTAssertEqual(outline(blocks("*")), "p(*)")
        XCTAssertEqual(outline(blocks("1.")), "p(1.)")
        XCTAssertEqual(outline(blocks("a | b and 3 * 4 = 12, #tag, C# and 5 # 6")), "p(a | b and 3 * 4 = 12, #tag, C# and 5 # 6)")
        XCTAssertEqual(outline(blocks("| no table |")), "p(| no table |)")
    }

    func testInlineMarks() {
        let found = marks("a **b** *c* ***d*** `e` ~~f~~")
        XCTAssertEqual([found["b"], found["c"], found["d"], found["e"], found["f"]], [2, 1, 3, 4, 32])
    }

    func testLineBreaksAndTags() {
        XCTAssertEqual(outline(blocks("one\ntwo  \nthree<br>four")), "p(one two\nthree\nfour)")
        XCTAssertEqual(outline(blocks("Use Array<String> and <b>bold</b>")), "p(Use Array<String> and bold)")
        XCTAssertEqual(outline(blocks("one\ntwo <b>x</b>", isOwn: true)), "p(one\ntwo <b>x</b>)")
    }

    // MARK: Files

    func testPicturesStayInPlace() {
        XCTAssertEqual(outline(blocks("Light:\n\n![MyCrew on iPhone, light and dark](/Users/a/x/light.png)\n\nthen ![b](</Users/a/My Files/b.jpg>) end")),
                       "p(Light:) picture /Users/a/x/light.png(MyCrew on iPhone, light and dark) p(then) picture /Users/a/My Files/b.jpg(b) p(end)")
        XCTAssertEqual(FilePath(path: "/Users/a/x/light.png").name, "light.png")
        XCTAssertEqual(outline(blocks("![far](https://example.com/a.png)")), "p(far)", "nothing is loaded from strangers")
    }

    func testPathsAreLinks() throws {
        func file(_ text: String) -> FilePath? {
            guard case .text(let text)? = blocks(text).first else { return nil }
            return text.runs.compactMap(\.link).first.flatMap(FilePath.init(url:))
        }
        XCTAssertEqual(file("see `/Users/a/plan.md`")?.path, "/Users/a/plan.md")
        XCTAssertEqual(file("see `/Users/a/My Files/ü.swift:12`")?.path, "/Users/a/My Files/ü.swift")
        XCTAssertEqual(file("see `/Users/a/a.swift:12`")?.line, 12)
        XCTAssertEqual(file("[plan](/Users/a/plan.md)")?.path, "/Users/a/plan.md")
        XCTAssertEqual(file("[plan](docs/plan.md#L7)")?.line, 7)
        for text in ["`npm test`", "`/goal`", "`and/or`", "`rm -rf /tmp/x.txt`", "`https://a.b/c.md`", "[web](https://example.com/a.md)", "[here](#part)"] { XCTAssertNil(file(text), text) }
        XCTAssertEqual(file("`docs/plan.md`")?.resolved(in: "/Users/a").path, "/Users/a/docs/plan.md")
    }

    // MARK: Marks for the app

    func testOptions() {
        let reply = ReplyText("Shall I?\n\n[OPTIONS: Yes | Only the *table* | No [later]]")
        XCTAssertEqual(reply.options, ["Yes", "Only the *table*", "No [later]"])
        XCTAssertEqual(reply.plain, "Shall I?")
        XCTAssertEqual(ReplyText("Write `[OPTIONS: A | B]` at the end").options, [])
        XCTAssertEqual(ReplyText("```\n[OPTIONS: A | B]\n```").options, [])
    }

    func testCommentsAndWidgets() {
        let reply = ReplyText("One<!-- keep-visible -->\n<!--\nhidden\n-->\n<mcwidget title=\"Sales\" height=\"3\">\n<b>raw</b>\n</mcwidget>\nTwo `<!-- shown -->`")
        XCTAssertEqual(reply.parts, [.markdown("One"), .widget(title: "Sales"), .markdown("Two `<!-- shown -->`")])
    }

    // MARK: While it is still coming in

    /// Raw signs of a table, a mark or a link must not flash up at any moment.
    func testNothingRawWhileStreaming() {
        let whole = "Look:\n\n| Part | State |\n|---|---:|\n| **A** | 1 |\n| B | 2 |\n\n- one\n- two **bold**\n\n[OPTIONS: Yes | No]"
        for end in whole.indices {
            for part in ReplyText(String(whole[..<end]), isStreaming: true).parts {
                guard case .markdown(let text) = part else { return XCTFail("a widget") }
                let shown = outline(blocks(text)).replacingOccurrences(of: "table[MyCrew.Markdown.Table.Side.left, MyCrew.Markdown.Table.Side.right]", with: "table")
                XCTAssertFalse(shown.contains("---") || shown.contains("OPTION") || shown.contains("p(|"), "\(shown) after \(whole[..<end])")
                XCTAssertFalse(shown.contains("h2("), "a dash is not a heading yet: \(whole[..<end])")
            }
        }
        XCTAssertEqual(outline(blocks("```swift\nlet a")), "code swift(let a)")
    }

    func testLongReplyIsQuick() {
        let text = String(repeating: "Some **bold** text with `code`.\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n- x\n  - y\n\n", count: 100)
        let start = Date()
        XCTAssertEqual(blocks(text).count, 300)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }
}
