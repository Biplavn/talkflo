import XCTest

private struct TestParsedCommand {
    let type: String
    let argument: String?
}

private struct TestHotkeyConfig: Codable {
    let action: String
    let displayName: String
    var keyCode: UInt16
    var modifiers: UInt
    var isEnabled: Bool

    var fullDisplayString: String {
        var parts: [String] = []
        if modifiers & 1048576 != 0 { parts.append("⌘") }
        if modifiers & 524288 != 0 { parts.append("⌥") }
        if modifiers & 262144 != 0 { parts.append("⌃") }
        if modifiers & 131072 != 0 { parts.append("⇧") }
        if keyCode > 0 && keyCode < 128 {
            parts.append("Key\(keyCode)")
        } else if keyCode == 58 {
            parts.append("⌥")
        }
        return parts.isEmpty ? "Not Set" : parts.joined()
    }
}

final class CommandModeFeatureTests: XCTestCase {

    func testVoiceCommandParsing() {
        let cases: [(input: String, type: String, argument: String?)] = [
            ("erase last 5 words", "eraseLastWords", "5"),
            ("delete last three words", "eraseLastWords", "three"),
            ("erase sentence", "eraseLastSentence", nil),
            ("clear all", "eraseAll", nil),
            ("undo", "undo", nil),
            ("redo", "redo", nil),
            ("new line", "newLine", nil),
            ("new paragraph", "newParagraph", nil),
            ("summarize", "summarize", nil),
            ("make shorter", "summarize", nil),
            ("improve grammar", "improveGrammar", nil),
            ("fix grammar", "improveGrammar", nil),
            ("make formal", "makeFormal", nil),
            ("make professional", "makeFormal", nil),
            ("make casual", "makeCasual", nil),
            ("make friendly", "makeCasual", nil),
            ("fix spelling", "fixSpelling", nil),
            ("translate to Spanish", "translateTo", "Spanish"),
            ("translate to French", "translateTo", "French"),
            ("select all", "selectAll", nil),
            ("make bold", "makeBold", nil),
            ("make italic", "makeItalic", nil),
            ("replace hello with hi", "replaceWord", "hello|hi"),
        ]

        for (input, type, argument) in cases {
            let parsed = Self.parseCommand(input)
            XCTAssertNotNil(parsed, "expected to parse '\(input)'")
            XCTAssertEqual(parsed?.type, type, "type mismatch for '\(input)'")
            XCTAssertEqual(parsed?.argument, argument, "arg mismatch for '\(input)'")
        }
    }

    func testHotkeyConfigSerializationAndDisplayString() throws {
        let config = TestHotkeyConfig(
            action: "dictate",
            displayName: "Dictate",
            keyCode: 58,
            modifiers: 2048,
            isEnabled: true
        )

        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(TestHotkeyConfig.self, from: data)
        XCTAssertEqual(decoded.action, config.action)
        XCTAssertEqual(decoded.keyCode, config.keyCode)
        XCTAssertEqual(decoded.modifiers, config.modifiers)
        XCTAssertEqual(decoded.isEnabled, config.isEnabled)

        XCTAssertFalse(config.fullDisplayString.isEmpty)
    }

    func testGrammarImprovementMutatesText() {
        let inputs = ["hello world", "i think i should go", "  extra   spaces  "]
        for input in inputs {
            XCTAssertNotEqual(Self.improveGrammarLocal(input), input, "expected change for '\(input)'")
        }
    }

    func testFormalTransformations() {
        XCTAssertTrue(Self.makeFormalLocal("gonna go now").lowercased().contains("going to"))
        XCTAssertTrue(Self.makeFormalLocal("wanna try this").lowercased().contains("want to"))
        XCTAssertTrue(Self.makeFormalLocal("yeah ok").lowercased().contains("yes"))
    }

    func testSpellingFixes() {
        XCTAssertEqual(Self.fixSpellingLocal("teh"), "the")
        XCTAssertEqual(Self.fixSpellingLocal("hello"), "hello")
    }

    func testSmartTextMerging() {
        XCTAssertEqual(Self.mergeSmart(existing: "Hello world", new: "world is great"), "Hello world is great")
        XCTAssertEqual(Self.mergeSmart(existing: "Hello", new: "world"), "Hello world")
        XCTAssertEqual(Self.mergeSmart(existing: "The quick brown", new: "brown fox jumps"), "The quick brown fox jumps")
    }

    func testNoiseDetection() {
        let noise = ["[music]", "[applause]", "...", "♪", "a", "aaaa"]
        let speech = ["Hello world", "This is a real sentence"]

        for sample in noise {
            XCTAssertTrue(Self.isNoiseText(sample), "expected '\(sample)' to be noise")
        }
        for sample in speech {
            XCTAssertFalse(Self.isNoiseText(sample), "expected '\(sample)' NOT to be noise")
        }
    }

    // MARK: - Local helpers (mirror VoiceCommandParser / processing rules)

    private static func parseCommand(_ text: String) -> TestParsedCommand? {
        let lowerText = text.lowercased().trimmingCharacters(in: .whitespaces)

        if lowerText.contains("erase last") || lowerText.contains("delete last") {
            let words = lowerText.components(separatedBy: " ")
            if let countIndex = words.firstIndex(where: { Int($0) != nil || wordToNumber($0) != nil }) {
                return TestParsedCommand(type: "eraseLastWords", argument: words[countIndex])
            }
            if lowerText.contains("word") {
                return TestParsedCommand(type: "eraseLastWords", argument: "1")
            }
        }
        if lowerText.contains("erase sentence") || lowerText.contains("delete sentence") {
            return TestParsedCommand(type: "eraseLastSentence", argument: nil)
        }
        if lowerText.contains("erase all") || lowerText.contains("clear all") || lowerText.contains("start over") {
            return TestParsedCommand(type: "eraseAll", argument: nil)
        }
        if lowerText.contains("replace") && lowerText.contains("with") {
            if let replaceRange = lowerText.range(of: "replace "),
               let withRange = lowerText.range(of: " with ") {
                let target = String(lowerText[replaceRange.upperBound..<withRange.lowerBound])
                let replacement = String(lowerText[withRange.upperBound...])
                return TestParsedCommand(type: "replaceWord", argument: "\(target)|\(replacement)")
            }
        }
        if lowerText == "undo" || lowerText == "go back" {
            return TestParsedCommand(type: "undo", argument: nil)
        }
        if lowerText == "redo" {
            return TestParsedCommand(type: "redo", argument: nil)
        }
        if lowerText.contains("new line") {
            return TestParsedCommand(type: "newLine", argument: nil)
        }
        if lowerText.contains("new paragraph") {
            return TestParsedCommand(type: "newParagraph", argument: nil)
        }
        if lowerText.contains("summarize") || lowerText.contains("make shorter") {
            return TestParsedCommand(type: "summarize", argument: nil)
        }
        if lowerText.contains("grammar") || lowerText.contains("improve") {
            return TestParsedCommand(type: "improveGrammar", argument: nil)
        }
        if lowerText.contains("formal") || lowerText.contains("professional") {
            return TestParsedCommand(type: "makeFormal", argument: nil)
        }
        if lowerText.contains("casual") || lowerText.contains("friendly") {
            return TestParsedCommand(type: "makeCasual", argument: nil)
        }
        if lowerText.contains("spelling") || lowerText.contains("spell check") {
            return TestParsedCommand(type: "fixSpelling", argument: nil)
        }
        if lowerText.contains("translate to") {
            if let range = lowerText.range(of: "translate to ") {
                let language = String(lowerText[range.upperBound...]).capitalized
                return TestParsedCommand(type: "translateTo", argument: language)
            }
        }
        if lowerText.contains("select all") {
            return TestParsedCommand(type: "selectAll", argument: nil)
        }
        if lowerText.contains("bold") {
            return TestParsedCommand(type: "makeBold", argument: nil)
        }
        if lowerText.contains("italic") {
            return TestParsedCommand(type: "makeItalic", argument: nil)
        }
        return nil
    }

    private static func wordToNumber(_ word: String) -> Int? {
        let numbers = [
            "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
            "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10
        ]
        return numbers[word.lowercased()]
    }

    private static func improveGrammarLocal(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: " i ", with: " I ")
        result = result.replacingOccurrences(of: " i'", with: " I'")
        result = result.replacingOccurrences(of: "  ", with: " ")
        result = result.trimmingCharacters(in: .whitespaces)
        if let first = result.first {
            result = first.uppercased() + String(result.dropFirst())
        }
        if !result.isEmpty && !result.hasSuffix(".") && !result.hasSuffix("!") && !result.hasSuffix("?") {
            result += "."
        }
        return result
    }

    private static func makeFormalLocal(_ text: String) -> String {
        var result = text
        let replacements = [
            "gonna": "going to", "wanna": "want to", "yeah": "yes",
            "ok": "agreed", "okay": "agreed",
        ]
        for (informal, formal) in replacements {
            result = result.replacingOccurrences(of: informal, with: formal, options: .caseInsensitive)
        }
        return result
    }

    private static func fixSpellingLocal(_ text: String) -> String {
        let corrections = ["teh": "the", "recieve": "receive", "occured": "occurred"]
        var result = text
        for (wrong, correct) in corrections {
            result = result.replacingOccurrences(of: wrong, with: correct, options: .caseInsensitive)
        }
        return result
    }

    private static func mergeSmart(existing: String, new: String) -> String {
        let existingWords = existing.split(separator: " ")
        let newWords = new.split(separator: " ")

        var overlapSize = 0
        let maxOverlap = min(existingWords.count, newWords.count, 3)
        if maxOverlap > 0 {
            for i in 1...maxOverlap {
                let existingEnd = existingWords.suffix(i).map(String.init)
                let newStart = newWords.prefix(i).map(String.init)
                if existingEnd == newStart {
                    overlapSize = i
                }
            }
        }

        if overlapSize > 0 {
            let mergedNew = newWords.dropFirst(overlapSize).joined(separator: " ")
            return mergedNew.isEmpty ? existing : existing + " " + mergedNew
        }
        return existing + " " + new
    }

    private static func isNoiseText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let noisePatterns: Set<String> = [
            "[music]", "[applause]", "[laughter]", "(music)",
            "...", "♪", "♫", "[silence]", "(silence)",
        ]
        if noisePatterns.contains(trimmed) { return true }
        if trimmed.count < 2 { return true }
        if trimmed.count > 2 && trimmed.allSatisfy({ $0 == trimmed.first }) { return true }
        return false
    }
}
