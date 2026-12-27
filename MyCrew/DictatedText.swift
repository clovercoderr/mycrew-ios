import Foundation

/// Joins what a recogniser hears to the text that is already there. Words once taken for good are never replaced.
struct DictatedText: Equatable {
    enum Heard: Sendable, Equatable {
        /// SpeechAnalyzer: only the newest part, again and again until it is final.
        case part(String, isFinal: Bool)
        /// SFSpeechRecognizer: everything since it last started over, which it does after a pause without saying so.
        case soFar(String, endsPart: Bool)
    }

    private var fixed: String
    private var loose = ""
    private var lastPart = ""

    init(after draft: String) { fixed = draft }

    var text: String { Self.join(fixed, loose) }

    mutating func hear(_ heard: Heard) {
        switch heard {
        case .part(let words, let isFinal):
            loose = words
            if isFinal { keep() }
        case .soFar(var words, let endsPart):
            guard !words.isEmpty else { return }
            // Its closing result can say the part once more that was kept already.
            if lastPart.split(separator: " ").count > 2, words.lowercased().hasPrefix(lastPart.lowercased()) { words = String(words.dropFirst(lastPart.count)) }
            if startsOver(words) { keep() }
            loose = words
            if endsPart { keep() }
        }
    }

    private mutating func keep() {
        guard !loose.trimmingCharacters(in: .whitespaces).isEmpty else { loose = ""; return }
        fixed = text
        (lastPart, loose) = (loose, "")
    }

    /// Fewer words than before and another beginning: new words, not a correction of the old ones.
    private func startsOver(_ words: String) -> Bool {
        let old = loose.lowercased().split(separator: " "), new = words.lowercased().split(separator: " ")
        guard let first = old.first, let now = new.first else { return false }
        return new.count < old.count && first != now
    }

    static func join(_ text: String, _ words: String) -> String {
        var words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        let isStart = text.allSatisfy(\.isWhitespace)
        if isStart { words = String(words.drop { ",.;:!? ".contains($0) }) }
        guard let first = words.first else { return text }
        let needsSpace = !isStart && text.last?.isWhitespace == false && !",.;:!?…)".contains(first)
        return text + (needsSpace ? " " : "") + words
    }
}
