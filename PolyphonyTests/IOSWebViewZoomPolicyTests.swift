import XCTest
@testable import Polyphony

final class IOSWebViewZoomPolicyTests: XCTestCase {
    func testAllowsSafariEquivalentPinchZoom() {
        XCTAssertTrue(IOSWebViewZoomPolicy.ignoresViewportScaleLimits)
        XCTAssertTrue(IOSWebViewZoomPolicy.bouncesZoom)
    }

    func testEffectiveZoomRangeIsOneToOneFive() {
        XCTAssertEqual(IOSWebViewZoomPolicy.effectiveMinimumZoomScale, 1.0)
        XCTAssertEqual(IOSWebViewZoomPolicy.effectiveMaximumZoomScale, 5.0)
        XCTAssertLessThan(
            IOSWebViewZoomPolicy.effectiveMinimumZoomScale,
            IOSWebViewZoomPolicy.effectiveMaximumZoomScale
        )
    }

    func testMaximumScaleExceedsMuseViewportLimit() {
        // Muse の viewport は maximum-scale=2 のため、制限を無視しないと
        // 2 倍より大きく拡大できない。
        let museMaximumScale: CGFloat = 2.0
        XCTAssertGreaterThan(
            IOSWebViewZoomPolicy.effectiveMaximumZoomScale,
            museMaximumScale
        )
    }
}
