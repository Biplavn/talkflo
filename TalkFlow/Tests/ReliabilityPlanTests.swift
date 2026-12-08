import XCTest
import AppKit
@testable import TalkFlow

final class ReliabilityPlanTests: XCTestCase {

    func testLegacyHotkeyModifiersMigrateToNSEventRawValues() {
        let legacyOption: UInt = 2048
        let normalized = HotkeyConfig.normalizedModifiers(legacyOption)
        XCTAssertEqual(normalized, UInt(NSEvent.ModifierFlags.option.rawValue))

        let legacyControlSpace = HotkeyConfig(
            action: "quick_command",
            keyCode: 49,
            modifiers: 4096,
            displayName: "Quick Command",
            isEnabled: true
        )
        XCTAssertEqual(
            legacyControlSpace.normalizedForCurrentModifierFlags.modifiers,
            UInt(NSEvent.ModifierFlags.control.rawValue)
        )
    }

    func testHandsFreeOverlapWithModifierOnlyDictationIsBlocked() {
        let configs = [
            HotkeyConfig(
                action: "dictate",
                keyCode: 58,
                modifiers: 0,
                displayName: "Hold to Dictate",
                isEnabled: true
            ),
            HotkeyConfig(
                action: "hands_free_toggle",
                keyCode: 49,
                modifiers: UInt(NSEvent.ModifierFlags.option.rawValue),
                displayName: "Hands Free",
                isEnabled: true
            )
        ]

        XCTAssertNotNil(HotkeySettingsView.shortcutConflictMessage(in: configs))
    }

    func testHandsFreeNonOverlappingShortcutIsAllowed() {
        let configs = [
            HotkeyConfig(
                action: "dictate",
                keyCode: 58,
                modifiers: 0,
                displayName: "Hold to Dictate",
                isEnabled: true
            ),
            HotkeyConfig(
                action: "hands_free_toggle",
                keyCode: 49,
                modifiers: UInt(NSEvent.ModifierFlags.control.rawValue),
                displayName: "Hands Free",
                isEnabled: true
            )
        ]

        XCTAssertNil(HotkeySettingsView.shortcutConflictMessage(in: configs))
    }

    func testBalancedModelRecommendationByHardware() {
        let gb: UInt64 = 1024 * 1024 * 1024

        XCTAssertEqual(
            TranscriptionEngine.recommendedModel(forLanguage: "en", physicalMemory: 8 * gb, isAppleSilicon: true),
            "small.en"
        )
        XCTAssertEqual(
            TranscriptionEngine.recommendedModel(forLanguage: "auto", physicalMemory: 16 * gb, isAppleSilicon: true),
            "medium"
        )
        XCTAssertEqual(
            TranscriptionEngine.recommendedModel(forLanguage: "en", physicalMemory: 32 * gb, isAppleSilicon: false),
            "base.en"
        )
    }

    func testLearnedVocabularyDoesNotOverrideCommonDictationWords() {
        XCTAssertFalse(SpeakerProfile.isSafeVocabularyTerm("Ent"))
        XCTAssertFalse(SpeakerProfile.isSafeVocabularyTerm("You"))
        XCTAssertFalse(OfflineBrain.isSafeVocabularyReplacement(original: "want"))
        XCTAssertFalse(OfflineBrain.isSafeVocabularyReplacement(candidate: "Ent"))
        XCTAssertTrue(SpeakerProfile.isSafeVocabularyTerm("WhisperKit"))
    }

    func testOfflineCleanupDoesNotUseUnsafeLearnedVocabulary() async {
        let result = await OfflineBrain.shared.process(
            "Do whatever you want to do",
            isFinal: true,
            appContext: nil,
            enhancementLevel: "balanced",
            customDictionary: ["Ent", "You"],
            language: "en",
            transcriptionMode: .native
        )

        XCTAssertFalse(result.processedText.contains("Ent"))
        XCTAssertTrue(result.processedText.lowercased().contains("want"))
        XCTAssertFalse(result.processedText.hasSuffix("?"))
        XCTAssertEqual(result.processedText, "Do whatever you want to do.")
    }

    func testOfflineCleanupStillFormatsRealQuestions() async {
        let result = await OfflineBrain.shared.process(
            "Do you want to continue",
            isFinal: true,
            appContext: nil,
            enhancementLevel: "balanced",
            customDictionary: [],
            language: "en",
            transcriptionMode: .native
        )

        XCTAssertEqual(result.processedText, "Do you want to continue?")
    }

    func testOfflineCleanupTrainingCorpusHandlesSmokePhrases() async {
        let cases: [(input: String, expected: String)] = [
            ("check one two three do whatever you want to do", "Check 1 2 3. Do whatever you want to do."),
            ("quick update i reviewed the launch notes and i think we should ship today", "Quick update. I reviewed the launch notes and I think we should ship today."),
            ("can you please share the file by five pm", "Can you please share the file by 5 PM?"),
        ]

        for testCase in cases {
            let result = await OfflineBrain.shared.process(
                testCase.input,
                isFinal: true,
                appContext: nil,
                enhancementLevel: "balanced",
                customDictionary: [],
                language: "en",
                transcriptionMode: .native
            )

            XCTAssertEqual(result.processedText, testCase.expected, "Input: \(testCase.input)")
        }
    }
}
