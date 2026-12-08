import Foundation
import XCTest
@testable import TalkFlow

final class PublicEditionPrivacyTests: XCTestCase {
    func testServiceUsesOnDeviceProcessor() async {
        // The public service has no endpoint or network configuration. Its
        // exposed entry point still handles synthetic input via on-device rules.
        let assistant = LLMService()
        let input = "one sentence. two sentences. three sentences. four sentences."
        let local = await LocalTextProcessor.process(text: input, instruction: "summarize")
        let result = await assistant.process(text: input, instruction: "summarize")
        XCTAssertNotNil(result)
        XCTAssertEqual(result, local)
    }

    func testSupportingFilesUseSeparatePublicEditionDirectory() {
        XCTAssertEqual(PublicEditionPaths.applicationSupport.lastPathComponent, "TalkFlo OSS")
        XCTAssertEqual(PublicEditionPaths.modelDownloads.deletingLastPathComponent(), PublicEditionPaths.applicationSupport)
    }

    func testTranscriptPersistenceIsOffUnlessExplicitlyEnabled() throws {
        let suite = "TalkFloPrivacyTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let finished = DictationEntry(id: UUID(), text: "Fictional sentence", timestamp: Date(), cancelled: false, wordCount: 2)
        let cancelled = DictationEntry(id: UUID(), text: "Discarded sample", timestamp: Date(), cancelled: true, wordCount: 2)

        XCTAssertFalse(DictationEntry.persistenceEnabled(defaults: defaults))
        DictationEntry.saveHistory([finished], defaults: defaults)
        XCTAssertNil(defaults.data(forKey: "TalkFlowHistory"))
        XCTAssertTrue(DictationEntry.loadHistory(defaults: defaults).isEmpty)

        DictationEntry.setPersistence(true, defaults: defaults)
        DictationEntry.saveHistory([finished, cancelled], defaults: defaults)
        XCTAssertEqual(DictationEntry.loadHistory(defaults: defaults), [finished])

        DictationEntry.setPersistence(false, defaults: defaults)
        XCTAssertNil(defaults.data(forKey: "TalkFlowHistory"))
        XCTAssertTrue(DictationEntry.loadHistory(defaults: defaults).isEmpty)
    }
}
