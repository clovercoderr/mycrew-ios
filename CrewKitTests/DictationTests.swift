import XCTest
@testable import MyCrew

/// Replays what the two recognisers of iOS report. The sequences with pauses were recorded from real speech.
final class DictationTests: XCTestCase {
    private func play(_ draft: String = "", _ heard: [DictatedText.Heard]) -> [String] {
        var text = DictatedText(after: draft)
        return heard.map { text.hear($0); return text.text }
    }

    func testPausesNeverReplaceWords() {
        let shown = play("", [
            .part("Please", isFinal: false), .part("Please open the garden", isFinal: false), .part("Please open the garden plan.", isFinal: true),
            // After five seconds of silence the recogniser starts anew.
            .part(" And", isFinal: false), .part(" And add the roses", isFinal: false), .part(" And add the roses.", isFinal: true),
            .part("", isFinal: false), .part(" Then", isFinal: false), .part(" Then stop", isFinal: true),
        ])
        XCTAssertEqual(shown[1], "Please open the garden")
        XCTAssertEqual(shown[3], "Please open the garden plan. And")
        XCTAssertEqual(shown[6], "Please open the garden plan. And add the roses.")
        XCTAssertEqual(shown.last, "Please open the garden plan. And add the roses. Then stop")
    }

    func testGermanAndLatePunctuation() {
        XCTAssertEqual(play("", [
            .part("Öffne bitte", isFinal: false), .part("Öffne bitte den Gartenplan", isFinal: true),
            .part(", und füge", isFinal: false), .part(", und füge die Rosen hinzu", isFinal: true),
        ]).last, "Öffne bitte den Gartenplan, und füge die Rosen hinzu")
    }

    func testCorrectionsOnlyTouchTheNewestPart() {
        XCTAssertEqual(play("", [
            .part("eins", isFinal: true), .part(" zwei Mal", isFinal: false), .part(" zweimal", isFinal: false), .part(" zweimal drei", isFinal: true),
        ]), ["eins", "eins zwei Mal", "eins zweimal", "eins zweimal drei"])
    }

    func testTextThatWasThereBefore() {
        XCTAssertEqual(play("Hello Theo,", [.part("the page", isFinal: true)]).last, "Hello Theo, the page")
        XCTAssertEqual(play("Hello Theo,\n", [.part(" the page", isFinal: true)]).last, "Hello Theo,\nthe page")
        XCTAssertEqual(play("> quoted\n\n", [.part(", yes", isFinal: true)]).last, "> quoted\n\n, yes")
        XCTAssertEqual(play("  ", [.part(". Hi", isFinal: true)]).last, "  Hi")
    }

    func testStoppedAndStartedAgain() {
        let first = play("", [.part("one two", isFinal: false), .part("one two", isFinal: true)]).last ?? ""
        // Typed in between, then a new round starts after everything in the field.
        XCTAssertEqual(play(first + " and", [.part("three", isFinal: false), .part("", isFinal: false), .part("three", isFinal: true)]).last, "one two and three")
    }

    // MARK: The older recogniser

    func testOlderRecogniserSaysWhereAPartEnds() {
        XCTAssertEqual(play("", [
            .soFar("Please", endsPart: false), .soFar("Please open the plan", endsPart: false), .soFar("Please open the plan", endsPart: true),
            .soFar("And add", endsPart: false), .soFar("And add the roses", endsPart: true), .soFar("", endsPart: true),
        ]).last, "Please open the plan And add the roses")
    }

    func testOlderRecogniserStartsOverWithoutSayingSo() {
        XCTAssertEqual(play("", [
            .soFar("Bitte öffne den Plan", endsPart: false), .soFar("Und", endsPart: false), .soFar("Und füge Rosen hinzu", endsPart: false),
            .soFar("Danach", endsPart: false), .soFar("Danach hör auf", endsPart: true),
        ]).last, "Bitte öffne den Plan Und füge Rosen hinzu Danach hör auf")
    }

    func testOlderRecogniserRepeatsNothing() {
        XCTAssertEqual(play("", [
            .soFar("one two three four", endsPart: true), .soFar("one two three four", endsPart: true), .soFar("one two three four five", endsPart: true),
        ]).last, "one two three four five")
    }
}
