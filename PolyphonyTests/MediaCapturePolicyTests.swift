import XCTest
@testable import Polyphony

final class MediaCapturePolicyTests: XCTestCase {
    private func evaluate(
        surface: MediaCaptureSurface = .account,
        originProtocol: String? = "https",
        originHost: String? = "muse.ai",
        kind: MediaCaptureKind = .microphone
    ) -> MediaCaptureOutcome {
        MediaCapturePolicy.evaluate(
            surface: surface,
            originProtocol: originProtocol,
            originHost: originHost,
            kind: kind
        )
    }

    func testAllowsMicrophoneFromMuseHTTPSInAccountTab() {
        XCTAssertEqual(evaluate(), .allowed)
        XCTAssertEqual(evaluate(originHost: "MUSE.AI"), .allowed)
        XCTAssertEqual(evaluate(originHost: "www.muse.ai"), .allowed)
        XCTAssertEqual(evaluate(originHost: "call.www.muse.ai"), .allowed)
    }

    func testAllowsMicrophoneFromMuseHTTPSInPopup() {
        XCTAssertEqual(evaluate(surface: .popup), .allowed)
        XCTAssertEqual(evaluate(surface: .popup, originHost: "app.muse.ai"), .allowed)
    }

    func testDeniesMicrophoneInBrowserTab() {
        XCTAssertEqual(evaluate(surface: .browser), .denied(.unsupportedSurface))
    }

    func testDeniesCameraRequests() {
        XCTAssertEqual(evaluate(kind: .camera), .denied(.unsupportedType))
        XCTAssertEqual(
            evaluate(surface: .popup, kind: .cameraAndMicrophone),
            .denied(.unsupportedType)
        )
        XCTAssertEqual(evaluate(kind: .unsupported), .denied(.unsupportedType))
    }

    func testDeniesNonHTTPSAndLookalikeHosts() {
        XCTAssertEqual(evaluate(originProtocol: "http"), .denied(.nonHTTPSOrigin))
        XCTAssertEqual(evaluate(originProtocol: "wss"), .denied(.nonHTTPSOrigin))
        XCTAssertEqual(evaluate(originHost: "evilmuse.ai"), .denied(.notMuseOrigin))
        XCTAssertEqual(evaluate(originHost: "muse.ai.example.com"), .denied(.notMuseOrigin))
        XCTAssertEqual(evaluate(originHost: "example.com"), .denied(.notMuseOrigin))
        XCTAssertEqual(evaluate(originHost: "facebook.com"), .denied(.notMuseOrigin))
    }

    func testDeniesMissingOrigin() {
        XCTAssertEqual(evaluate(originProtocol: nil), .denied(.missingOrigin))
        XCTAssertEqual(evaluate(originProtocol: ""), .denied(.missingOrigin))
        XCTAssertEqual(evaluate(originHost: nil), .denied(.missingOrigin))
        XCTAssertEqual(evaluate(originHost: "  "), .denied(.missingOrigin))
        XCTAssertEqual(evaluate(originProtocol: "about"), .denied(.nonHTTPSOrigin))
    }

    func testAllowedRequestsMapToGrantAndDeniedRequestsMapToDeny() {
        XCTAssertEqual(MediaCaptureOutcome.allowed.permissionDecision, .grant)
        let denyReasons: [MediaCaptureDenyReason] = [
            .unsupportedSurface,
            .unsupportedType,
            .missingOrigin,
            .nonHTTPSOrigin,
            .notMuseOrigin
        ]
        for reason in denyReasons {
            XCTAssertEqual(
                MediaCaptureOutcome.denied(reason).permissionDecision,
                .deny
            )
        }
    }
}
