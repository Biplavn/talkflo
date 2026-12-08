import XCTest
@testable import TalkFlow

@MainActor
final class TextInserterTargetPIDTests: XCTestCase {
    func testOriginalEditorInSameAppRemainsEligible() {
        XCTAssertTrue(TextInserter.isSameEditor(capturedPID: 100, captured: "draft", currentPID: 100, current: "draft", equal: ==))
    }

    func testDifferentFieldInSameAppIsRejected() {
        XCTAssertFalse(TextInserter.isSameEditor(capturedPID: 100, captured: "draft", currentPID: 100, current: "search", equal: ==))
    }

    func testDifferentAppOrMissingFieldIsRejected() {
        XCTAssertFalse(TextInserter.isSameEditor(capturedPID: 100, captured: "draft", currentPID: 200, current: "draft", equal: ==))
        XCTAssertFalse(TextInserter.isSameEditor(capturedPID: 100, captured: "draft", currentPID: 100, current: nil, equal: ==))
    }

    func testNilTargetNeverInvokesExternalWriteAndRetainsHistory() {
        var history: [String] = []
        let result = DictationDelivery.finish("fixture", target: nil as String?, insert: { _, _ in
            XCTFail("nil target must never write")
            return true
        }, saveHistory: { history.append($0) })
        XCTAssertEqual(result, .historyOnly)
        XCTAssertEqual(history, ["fixture"])
    }

    func testDeliveryHistoryOnRejectedTarget() {
        var history: [String] = []
        let result = DictationDelivery.finish("fixture", target: "original", insert: { _, target in
            TextInserter.isSameEditor(capturedPID: 100, captured: target, currentPID: 100, current: "other", equal: ==)
        }, saveHistory: { history.append($0) })
        XCTAssertEqual(result, .historyOnly)
        XCTAssertEqual(history, ["fixture"])
    }

    func testEmptyTextHasNoSideEffects() {
        XCTAssertEqual(DictationDelivery.finish("", target: "fixture", insert: { _, _ in XCTFail("must not insert"); return false },
            saveHistory: { _ in XCTFail("must not save") }), .empty)
    }
}
