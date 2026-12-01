import XCTest
@testable import Polyphony

final class EnterNewlineLabelPolicyTests: XCTestCase {
    func testShowsLabelAtAndAboveThreshold() {
        XCTAssertTrue(
            EnterNewlineLabelPolicy.shouldShowEnterNewlineLabel(
                width: EnterNewlineLabelPolicy.minimumWidthForLabel
            )
        )
        XCTAssertTrue(
            EnterNewlineLabelPolicy.shouldShowEnterNewlineLabel(
                width: EnterNewlineLabelPolicy.minimumWidthForLabel + 1
            )
        )
        XCTAssertTrue(
            EnterNewlineLabelPolicy.shouldShowEnterNewlineLabel(width: 1024)
        )
    }

    func testHidesLabelBelowThreshold() {
        XCTAssertFalse(
            EnterNewlineLabelPolicy.shouldShowEnterNewlineLabel(
                width: EnterNewlineLabelPolicy.minimumWidthForLabel - 1
            )
        )
        XCTAssertFalse(
            EnterNewlineLabelPolicy.shouldShowEnterNewlineLabel(width: 393)
        )
        XCTAssertFalse(
            EnterNewlineLabelPolicy.shouldShowEnterNewlineLabel(width: 0)
        )
    }
}
