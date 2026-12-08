import XCTest
@testable import TalkFlow

@MainActor
final class TranscriptionEngineCacheTests: XCTestCase {

    /// Repeated final passes over identical raw text must not re-clean
    /// already-cleaned output. After the first intermediate pass memoizes
    /// (rawInput, cleanOutput), `selectFinalEnhancementInput` must return the
    /// raw input on the second call so the rules don't stack.
    func testIntermediateMemoIsReusedOnSecondPass() {
        let engine = TranscriptionEngine()

        // First call: nothing memoized — the selector returns currentText
        // verbatim, which represents a fresh raw transcript with no prior
        // intermediate cleanup.
        let raw = "hello world"
        XCTAssertEqual(engine.selectFinalEnhancementInput(currentText: raw), raw)

        // Simulate the intermediate OfflineBrain pass landing: it memoizes
        // (raw → clean) and then sets currentText to the cleaned output.
        let cleaned = "Hello world."
        engine.lastIntermediateRawInput = raw
        engine.lastIntermediateCleanOutput = cleaned

        // Second pass — the final OfflineBrain run sees currentText == cleaned
        // and must feed the RAW input back through the rules instead of the
        // already-cleaned text. This is the cache-hit path.
        XCTAssertEqual(
            engine.selectFinalEnhancementInput(currentText: cleaned),
            raw,
            "memo cache hit should redirect the final pass to the raw input"
        )
    }

    /// Cache miss: if the intermediate memo doesn't match currentText (e.g.,
    /// new audio came in and changed the transcript), the selector must fall
    /// back to currentText as-is.
    func testIntermediateMemoIgnoredWhenCurrentTextDiffers() {
        let engine = TranscriptionEngine()
        engine.lastIntermediateRawInput = "stale raw"
        engine.lastIntermediateCleanOutput = "Stale clean."

        let updated = "completely different text"
        XCTAssertEqual(engine.selectFinalEnhancementInput(currentText: updated), updated)
    }

    /// If only one half of the memo is set (defensive sanity), the selector
    /// must not crash and must return currentText.
    func testIntermediateMemoRequiresBothHalves() {
        let engine = TranscriptionEngine()

        engine.lastIntermediateRawInput = "raw only"
        engine.lastIntermediateCleanOutput = nil
        XCTAssertEqual(engine.selectFinalEnhancementInput(currentText: "raw only"), "raw only")

        engine.lastIntermediateRawInput = nil
        engine.lastIntermediateCleanOutput = "clean only"
        XCTAssertEqual(engine.selectFinalEnhancementInput(currentText: "clean only"), "clean only")
    }
}
