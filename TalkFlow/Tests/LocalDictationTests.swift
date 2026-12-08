import XCTest
@testable import TalkFlow

final class LocalDictationTests: XCTestCase {
    func testDictionaryCorrectsNamesWithoutChangingOtherWords() {
        XCTAssertEqual(LocalDictation.applyDictionary("we met ati hasik near champaner and parsonic", entries: [
            "ati hasik → Aitihasik", "Champaner", "Parson"
        ]), "we met Aitihasik near Champaner and parsonic")
    }

    func testDictionaryUsesLongestMatchLiteralOutputAndDoesNotCascade() {
        XCTAssertEqual(LocalDictation.applyDictionary("a tool, tool", entries: [
            "a tool → A$1", "tool → Widget", "widget → should not cascade"
        ]), "A$1, Widget")
    }

    func testDictionaryMatchesNativeScriptWholeWords() {
        XCTAssertEqual(LocalDictation.applyDictionary("नई दिल्ली में दिल्लीवाला", entries: [
            "दिल्ली → Delhi"
        ]), "नई Delhi में दिल्लीवाला")
    }

    func testCleanupIsAnOptionalPreviewAndKeepsWords() {
        let snapshot = "umm  call tomorrow  !\n\nkeep  the notes"
        XCTAssertEqual(LocalDictation.cleanupPreview(snapshot, forMail: false), "umm call tomorrow!\n\nkeep the notes")
        XCTAssertEqual(LocalDictation.cleanupPreview(snapshot, forMail: true), "Umm call tomorrow!\n\nkeep the notes.")
        XCTAssertEqual(LocalDictation.cleanupPreview("कल मिलते हैं", forMail: true), "कल मिलते हैं।")
        XCTAssertEqual(LocalDictation.cleanupPreview("", forMail: true), "")
    }

    func testReuseRequiresExactDecodedAudioAndNonemptyText() {
        let original = DictationAudioExtent(sampleCount: 24000, discarded: 0)
        XCTAssertTrue(original.canReuse(lastDecoded: original, hasText: true))
        XCTAssertFalse(original.canReuse(lastDecoded: original, hasText: false))
        XCTAssertFalse(original.canReuse(lastDecoded: nil, hasText: true))
        XCTAssertFalse(DictationAudioExtent(sampleCount: 24001, discarded: 0).canReuse(lastDecoded: original, hasText: true))
        XCTAssertFalse(DictationAudioExtent(sampleCount: 24000, discarded: 1).canReuse(lastDecoded: original, hasText: true))
    }
}
