import XCTest
@testable import Polyphony

final class URLPolicyTests: XCTestCase {
    func testAllowsMuseAndLoginProviderHosts() {
        XCTAssertTrue(URLPolicy.isAllowed(URL(string: "https://muse.ai/")!))
        XCTAssertTrue(URLPolicy.isAllowed(URL(string: "https://www.muse.ai/videos")!))
        XCTAssertTrue(URLPolicy.isAllowed(URL(string: "https://auth.muse.ai/login")!))
        XCTAssertTrue(URLPolicy.isAllowed(URL(string: "http://muse.ai/")!))
        XCTAssertTrue(URLPolicy.isAllowed(URL(string: "https://www.facebook.com/login")!))
        XCTAssertTrue(URLPolicy.isAllowed(URL(string: "https://m.facebook.com/")!))
        XCTAssertTrue(URLPolicy.isAllowed(URL(string: "https://auth.meta.com/")!))
    }

    func testRejectsLookalikeHosts() {
        XCTAssertFalse(URLPolicy.isAllowed(URL(string: "https://muse.ai.example.com/")!))
        XCTAssertFalse(URLPolicy.isAllowed(URL(string: "https://example.com/")!))
        XCTAssertFalse(URLPolicy.isAllowed(URL(string: "https://facebook.com.example.com/")!))
        XCTAssertFalse(URLPolicy.isAllowed(URL(string: "https://notfacebook.com/")!))
        XCTAssertFalse(URLPolicy.isAllowed(URL(string: "https://auth.meta.com.example.com/")!))
    }

    func testMainFrameExternalNavigationOpensExternally() {
        XCTAssertEqual(
            URLPolicy.disposition(for: URL(string: "https://example.com/")!, isMainFrame: true),
            .openExternally
        )
        XCTAssertEqual(
            URLPolicy.disposition(for: URL(string: "https://www.facebook.com/")!, isMainFrame: true),
            .allow
        )
    }

    func testSubframeNavigationStaysInWebView() {
        XCTAssertEqual(
            URLPolicy.disposition(for: URL(string: "https://example.com/embed")!, isMainFrame: false),
            .allow
        )
        XCTAssertEqual(
            URLPolicy.disposition(for: URL(string: "about:blank")!, isMainFrame: false),
            .allow
        )
    }

    func testUnsafeSchemesAreBlockedInAnyFrame() {
        for isMainFrame in [true, false] {
            XCTAssertEqual(
                URLPolicy.disposition(for: URL(string: "javascript:alert(1)")!, isMainFrame: isMainFrame),
                .block
            )
            XCTAssertEqual(
                URLPolicy.disposition(for: URL(string: "file:///tmp/example.html")!, isMainFrame: isMainFrame),
                .block
            )
            XCTAssertEqual(
                URLPolicy.disposition(for: URL(string: "data:text/html,example")!, isMainFrame: isMainFrame),
                .block
            )
        }

        XCTAssertFalse(URLPolicy.canOpenExternally(URL(string: "javascript:alert(1)")!))
        XCTAssertFalse(URLPolicy.canOpenExternally(URL(string: "file:///tmp/example.html")!))
        XCTAssertTrue(URLPolicy.canOpenExternally(URL(string: "https://example.com/")!))
    }
}
