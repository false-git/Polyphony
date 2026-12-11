import CoreGraphics
import XCTest
@testable import Polyphony

final class PopupWindowPlacementTests: XCTestCase {
    private let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let minimum = CGSize(width: 360, height: 480)

    func testCentersOnParentWhenFrameFitsVisibleArea() {
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: CGRect(x: 100, y: 100, width: 1000, height: 700),
            visibleFrame: visible,
            desiredSize: CGSize(width: 480, height: 720),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 360, y: 90, width: 480, height: 720))
    }

    func testMovesFrameInsideWhenParentCenteredFrameOverflowsBottom() {
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: CGRect(x: 0, y: 0, width: 1000, height: 400),
            visibleFrame: visible,
            desiredSize: CGSize(width: 480, height: 720),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 260, y: 0, width: 480, height: 720))
        XCTAssertTrue(visible.contains(frame))
    }

    func testMovesFrameInsideWhenParentCenteredFrameOverflowsTop() {
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: CGRect(x: 0, y: 500, width: 1000, height: 400),
            visibleFrame: visible,
            desiredSize: CGSize(width: 480, height: 720),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 260, y: 180, width: 480, height: 720))
        XCTAssertTrue(visible.contains(frame))
    }

    func testRespectsVisibleFrameInsetsForMenuBarAndDock() {
        let insetVisible = CGRect(x: 0, y: 50, width: 1440, height: 800)
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: CGRect(x: 0, y: 0, width: 1000, height: 400),
            visibleFrame: insetVisible,
            desiredSize: CGSize(width: 480, height: 720),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 260, y: 50, width: 480, height: 720))
        XCTAssertTrue(insetVisible.contains(frame))
    }

    func testShrinksHeightToVisibleAreaWhileKeepingMinimumHeight() {
        let shortVisible = CGRect(x: 0, y: 0, width: 1440, height: 600)
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: CGRect(x: 0, y: 0, width: 1000, height: 400),
            visibleFrame: shortVisible,
            desiredSize: CGSize(width: 480, height: 720),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 260, y: 0, width: 480, height: 600))
        XCTAssertGreaterThanOrEqual(frame.height, minimum.height)
        XCTAssertTrue(shortVisible.contains(frame))
    }

    func testShrinksWidthToVisibleAreaWhileKeepingMinimumWidth() {
        let narrowVisible = CGRect(x: 0, y: 0, width: 800, height: 900)
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: CGRect(x: 0, y: 0, width: 1000, height: 800),
            visibleFrame: narrowVisible,
            desiredSize: CGSize(width: 1200, height: 720),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 0, y: 40, width: 800, height: 720))
        XCTAssertGreaterThanOrEqual(frame.width, minimum.width)
        XCTAssertTrue(narrowVisible.contains(frame))
    }

    func testKeepsMinimumSizeWhenDesiredSizeIsSmaller() {
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: CGRect(x: 0, y: 0, width: 1000, height: 800),
            visibleFrame: visible,
            desiredSize: CGSize(width: 300, height: 400),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 320, y: 160, width: 360, height: 480))
    }

    func testCentersInVisibleAreaWhenParentIsUnavailable() {
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: nil,
            visibleFrame: visible,
            desiredSize: CGSize(width: 480, height: 720),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 480, y: 90, width: 480, height: 720))
    }

    func testCentersOnParentWhenNoVisibleFrameIsAvailable() {
        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: CGRect(x: 0, y: 0, width: 1000, height: 800),
            visibleFrame: nil,
            desiredSize: CGSize(width: 480, height: 720),
            minimumSize: minimum
        )

        XCTAssertEqual(frame, CGRect(x: 260, y: 40, width: 480, height: 720))
    }
}
