import AppKit
import XCTest
@testable import Polyphony

final class WindowFrameClampingTests: XCTestCase {
    private let primary = NSRect(x: 0, y: 0, width: 1440, height: 900)

    func testVisibleFrameIsUnchanged() {
        let frame = NSRect(x: 100, y: 100, width: 1000, height: 700)

        let result = WindowFrameClamping.clampedFrame(frame, visibleFrames: [primary])

        XCTAssertEqual(result, frame)
    }

    func testCompletelyOffscreenFrameMovesInside() {
        let frame = NSRect(x: -5000, y: -5000, width: 1000, height: 700)

        let result = WindowFrameClamping.clampedFrame(frame, visibleFrames: [primary])
        let intersection = primary.intersection(result)

        XCTAssertFalse(intersection.isNull)
        XCTAssertGreaterThanOrEqual(intersection.width, 100)
        XCTAssertGreaterThanOrEqual(intersection.height, 100)
        XCTAssertGreaterThanOrEqual(result.minX, primary.minX)
        XCTAssertGreaterThanOrEqual(result.minY, primary.minY)
        XCTAssertLessThanOrEqual(result.maxX, primary.maxX)
        XCTAssertLessThanOrEqual(result.maxY, primary.maxY)
    }

    func testFrameAboveScreenMovesInside() {
        let frame = NSRect(x: 200, y: 2000, width: 1000, height: 700)

        let result = WindowFrameClamping.clampedFrame(frame, visibleFrames: [primary])

        XCTAssertLessThanOrEqual(result.maxY, primary.maxY)
        XCTAssertGreaterThanOrEqual(result.minY, primary.minY)
    }

    func testOversizedFrameIsClampedToVisibleSize() {
        let frame = NSRect(x: -200, y: -200, width: 3000, height: 2000)

        let result = WindowFrameClamping.clampedFrame(frame, visibleFrames: [primary])

        XCTAssertLessThanOrEqual(result.width, primary.width)
        XCTAssertLessThanOrEqual(result.height, primary.height)
        XCTAssertGreaterThanOrEqual(result.minX, primary.minX)
        XCTAssertGreaterThanOrEqual(result.minY, primary.minY)
        XCTAssertLessThanOrEqual(result.maxX, primary.maxX)
        XCTAssertLessThanOrEqual(result.maxY, primary.maxY)
    }

    func testFrameOnSecondaryScreenIsNotMoved() {
        let secondary = NSRect(x: 1440, y: 0, width: 1920, height: 1080)
        let frame = NSRect(x: 1600, y: 100, width: 1000, height: 700)

        let result = WindowFrameClamping.clampedFrame(
            frame,
            visibleFrames: [primary, secondary]
        )

        XCTAssertEqual(result, frame)
    }

    func testFrameWithOnlyTinySliverVisibleIsMoved() {
        let frame = NSRect(x: 1400, y: 100, width: 1000, height: 700)

        let result = WindowFrameClamping.clampedFrame(frame, visibleFrames: [primary])
        let intersection = primary.intersection(result)

        XCTAssertGreaterThanOrEqual(intersection.width, 100)
        XCTAssertGreaterThanOrEqual(intersection.height, 100)
    }
}
