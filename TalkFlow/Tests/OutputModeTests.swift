import XCTest
@testable import TalkFlow

final class OutputModeTests: XCTestCase {

    func testSimpleModelPresetsMapToExpectedWhisperModels() {
        XCTAssertEqual(WhisperModelPreset.fast.modelName(englishOnly: true), "tiny.en")
        XCTAssertEqual(WhisperModelPreset.fast.modelName(englishOnly: false), "tiny")
        XCTAssertEqual(WhisperModelPreset.balanced.modelName(englishOnly: true), "small.en")
        XCTAssertEqual(WhisperModelPreset.balanced.modelName(englishOnly: false), "small")
        XCTAssertEqual(WhisperModelPreset.mostAccurate.modelName(englishOnly: true), "medium.en")
        XCTAssertEqual(WhisperModelPreset.mostAccurate.modelName(englishOnly: false), "medium")
    }

    func testSimpleModelPresetReadsExistingRawModels() {
        XCTAssertEqual(WhisperModelPreset.preset(for: "tiny"), .fast)
        XCTAssertEqual(WhisperModelPreset.preset(for: "base.en"), .fast)
        XCTAssertEqual(WhisperModelPreset.preset(for: "small"), .balanced)
        XCTAssertEqual(WhisperModelPreset.preset(for: "large-v3-turbo"), .mostAccurate)
    }

    func testAsItIsHinglishSettingsUseCodeSwitchWithoutTranslation() {
        var settings = TalkFlowSettings()
        settings.asItIsSpokenStyle = .hinglish
        settings.whisperModel = "small.en"

        settings.applyOutputModeDefaults(.codeSwitch)

        XCTAssertEqual(settings.transcriptionMode, .codeSwitch)
        XCTAssertEqual(settings.asItIsSpokenStyle, .hinglish)
        XCTAssertEqual(settings.codeSwitchPrimaryLanguage, "en")
        XCTAssertEqual(settings.codeSwitchSecondaryLanguage, "hi")
        XCTAssertEqual(settings.translationTargetLanguage, "en")
        XCTAssertEqual(settings.whisperModel, "small")
    }

    func testAsItIsEnglishDoesNotUseHinglishCorrectionPath() {
        var settings = TalkFlowSettings()
        settings.asItIsSpokenStyle = .english
        settings.whisperModel = "small.en"

        settings.applyOutputModeDefaults(.codeSwitch)

        XCTAssertEqual(settings.transcriptionMode, .codeSwitch)
        XCTAssertEqual(settings.codeSwitchPrimaryLanguage, "en")
        XCTAssertEqual(settings.codeSwitchSecondaryLanguage, "en")
        XCTAssertEqual(settings.whisperModel, "small.en")
    }

    func testTranslateModeDefaultsToEnglishOutput() {
        var settings = TalkFlowSettings()
        settings.translationSourceLanguage = "hi"
        settings.translationTargetLanguage = "hi"
        settings.whisperModel = "small.en"

        settings.applyOutputModeDefaults(.translation)

        XCTAssertEqual(settings.transcriptionMode, .translation)
        XCTAssertEqual(settings.translationSourceLanguage, "auto")
        XCTAssertEqual(settings.translationTargetLanguage, "en")
        XCTAssertEqual(settings.whisperModel, "small")
    }

    func testNativeModeDoesNotKeepLegacyHinglishLanguage() {
        var settings = TalkFlowSettings()
        settings.language = "hinglish"

        settings.applyOutputModeDefaults(.native)

        XCTAssertEqual(settings.transcriptionMode, .native)
        XCTAssertEqual(settings.language, "auto")
    }

    func testAsItIsHinglishExamplesStayRomanAndUntranslated() async {
        let processor = CodeSwitchProcessor.shared
        let cases: [(input: String, expected: String)] = [
            ("sure man karta hu call", "Sure man. Karta hu call."),
            ("kal meeting hai", "Kal meeting hai."),
            ("main abhi aa raha hu", "Main abhi aa raha hu."),
        ]

        for (input, expected) in cases {
            let result = await processor.process(input, primaryLanguage: "en", secondaryLanguage: "hi")
            XCTAssertEqual(result, expected)
            XCTAssertFalse(containsDevanagari(result), "Expected Roman output for '\(input)', got '\(result)'")
            XCTAssertFalse(result.localizedCaseInsensitiveContains("tomorrow meeting"), "Should not translate '\(input)'")
            XCTAssertFalse(result.localizedCaseInsensitiveContains("I will call"), "Should preserve Hinglish wording for '\(input)'")
        }
    }

    func testAsItIsHinglishRomanizesNativeHindiScript() async {
        let result = await CodeSwitchProcessor.shared.process(
            "Sure man. करता हु call",
            primaryLanguage: "en",
            secondaryLanguage: "hi"
        )

        XCTAssertTrue(result.localizedCaseInsensitiveContains("Sure man"))
        XCTAssertTrue(result.localizedCaseInsensitiveContains("call"))
        XCTAssertFalse(containsDevanagari(result), "Expected Romanized Hinglish, got '\(result)'")
    }

    private func containsDevanagari(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x0900...0x097F).contains(scalar.value) || (0xA8E0...0xA8FF).contains(scalar.value)
        }
    }
}
