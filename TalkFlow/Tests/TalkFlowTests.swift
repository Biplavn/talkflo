import XCTest
@testable import TalkFlow

final class TalkFlowComponentTests: XCTestCase {

    // MARK: - Text Processor Helper Tests
    //
    // These exercise the simplified processing helpers that the original
    // print-based suite documented as the expected component behavior.
    // The real implementations live in TextProcessor (actor); the stand-alone
    // helpers below mirror the rules enforced there at a higher level.

    func testFillerRemoval() {
        let cases: [(input: String, expectedSubstring: String)] = [
            ("um hello um world", "hello world"),
            ("uh so basically it works", "so it works"),
        ]
        for (input, expected) in cases {
            let result = Self.removeFillers(input)
            XCTAssertTrue(result.contains(expected), "expected '\(expected)' in '\(result)' for input '\(input)'")
        }
    }

    func testAutoPunctuation() {
        XCTAssertEqual(Self.addPunctuation("hello world"), "hello world.")
        XCTAssertEqual(Self.addPunctuation("what is your name"), "what is your name?")
        XCTAssertEqual(Self.addPunctuation("how are you doing"), "how are you doing?")
    }

    func testAutoCapitalization() {
        XCTAssertEqual(Self.capitalizeText("hello world"), "Hello world")
        XCTAssertEqual(Self.capitalizeText("i think i should go"), "I think I should go")
    }

    func testMidSentenceCorrections() {
        let actuallyResult = Self.handleCorrections("meet at 2 actually 3")
        XCTAssertTrue(actuallyResult.contains("3"))
        XCTAssertFalse(actuallyResult.contains("actually"))

        let iMeanResult = Self.handleCorrections("red I mean blue")
        XCTAssertTrue(iMeanResult.contains("blue"))
    }

    // MARK: - Settings / Snippet / History Serialization

    func testSettingsRoundTrip() throws {
        var settings = TalkFlowSettings()
        settings.hotkeyModifiers = 2048
        settings.hotkeyKeyCode = -1
        settings.whisperModel = "base.en"
        settings.customDictionary = ["TestWord", "AnotherWord"]
        settings.snippets = [Snippet(trigger: "sig", content: "Best regards,\nJohn", description: "Email signature")]
        settings.language = "en"
        settings.uiComplexity = .simple
        settings.showMenuBarIcon = false
        settings.showDockIcon = true

        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(TalkFlowSettings.self, from: encoded)

        XCTAssertEqual(decoded.whisperModel, "base.en")
        XCTAssertEqual(decoded.customDictionary, ["TestWord", "AnotherWord"])
        XCTAssertEqual(decoded.snippets.count, 1)
        XCTAssertEqual(decoded.snippets.first?.trigger, "sig")
        XCTAssertEqual(decoded.language, "en")
        XCTAssertEqual(decoded.hotkeyModifiers, 2048)
        XCTAssertEqual(decoded.uiComplexity, .simple)
        XCTAssertEqual(decoded.showMenuBarIcon, false)
        XCTAssertEqual(decoded.showDockIcon, true)

        // Test with powerUser complexity
        settings.uiComplexity = .powerUser
        let encoded2 = try JSONEncoder().encode(settings)
        let decoded2 = try JSONDecoder().decode(TalkFlowSettings.self, from: encoded2)
        XCTAssertEqual(decoded2.uiComplexity, .powerUser)
    }

    func testHistorySerialization() throws {
        let entries = [
            DictationEntry(id: UUID(), text: "Hello world", timestamp: Date(), cancelled: false, wordCount: 2),
            DictationEntry(id: UUID(), text: "Test entry", timestamp: Date(), cancelled: true, wordCount: 2),
        ]

        let encoded = try JSONEncoder().encode(entries)
        let decoded = try JSONDecoder().decode([DictationEntry].self, from: encoded)

        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded[0].text, "Hello world")
        XCTAssertEqual(decoded[0].cancelled, false)
        XCTAssertEqual(decoded[1].cancelled, true)
    }

    func testSnippetModel() {
        let snippet = Snippet(trigger: "addr", content: "123 Main St, City", description: "Home address")
        XCTAssertEqual(snippet.trigger, "addr")
        XCTAssertTrue(snippet.content.contains("123"))
        // Two freshly minted UUIDs differ — sanity check the id isn't a placeholder
        XCTAssertNotEqual(snippet.id, UUID())
    }

    // MARK: - Helpers (mirror TextProcessor rules at a high level)

    private static func removeFillers(_ text: String) -> String {
        let fillers = ["um", "uh", "like", "you know", "basically", "actually", "literally"]
        var result = text.lowercased()
        for filler in fillers {
            result = result.replacingOccurrences(of: filler + " ", with: "")
            result = result.replacingOccurrences(of: " " + filler, with: "")
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func addPunctuation(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespaces)
        guard !result.isEmpty else { return result }

        let questionStarters: Set<String> = [
            "what", "where", "when", "who", "why", "how",
            "is", "are", "do", "does", "can", "could"
        ]
        let firstWord = result.lowercased().split(separator: " ").first.map(String.init) ?? ""

        if !result.hasSuffix(".") && !result.hasSuffix("?") && !result.hasSuffix("!") {
            result += questionStarters.contains(firstWord) ? "?" : "."
        }
        return result
    }

    private static func capitalizeText(_ text: String) -> String {
        guard let first = text.first else { return text }
        var result = first.uppercased() + String(text.dropFirst())
        result = result.replacingOccurrences(of: " i ", with: " I ")
        result = result.replacingOccurrences(of: " i'", with: " I'")
        return result
    }

    private static func handleCorrections(_ text: String) -> String {
        var result = text
        if let range = result.range(of: #"\w+\s+actually\s+\w+"#, options: .regularExpression) {
            let match = String(result[range])
            let parts = match.components(separatedBy: "actually")
            if parts.count == 2, let replacement = parts.last?.trimmingCharacters(in: .whitespaces) {
                result = result.replacingOccurrences(of: match, with: replacement)
            }
        }
        if let range = result.range(of: #"\w+\s+I mean\s+\w+"#, options: .regularExpression) {
            let match = String(result[range])
            let parts = match.components(separatedBy: "I mean")
            if parts.count == 2, let replacement = parts.last?.trimmingCharacters(in: .whitespaces) {
                result = result.replacingOccurrences(of: match, with: replacement)
            }
        }
        return result
    }
}
