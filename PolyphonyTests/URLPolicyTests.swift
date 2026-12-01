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

    func testMainFrameExternalNavigationOpensInBrowserTab() {
        let httpsURL = URL(string: "https://example.com/path?q=1")!
        XCTAssertEqual(
            URLPolicy.accountIntent(for: httpsURL, isMainFrame: true),
            .openInBrowserTab(httpsURL)
        )

        let httpURL = URL(string: "http://example.com/")!
        XCTAssertEqual(
            URLPolicy.accountIntent(for: httpURL, isMainFrame: true),
            .openInBrowserTab(httpURL)
        )

        let lookalike = URL(string: "https://muse.ai.example.com/")!
        XCTAssertEqual(
            URLPolicy.accountIntent(for: lookalike, isMainFrame: true),
            .openInBrowserTab(lookalike)
        )
    }

    func testAllowedDomainsStayInAccountTab() {
        let allowed = [
            "https://muse.ai/",
            "https://www.muse.ai/videos",
            "https://www.facebook.com/login",
            "https://auth.meta.com/",
        ]

        for raw in allowed {
            let url = URL(string: raw)!
            XCTAssertEqual(URLPolicy.accountIntent(for: url, isMainFrame: true), .allow, raw)
            XCTAssertEqual(URLPolicy.accountIntent(for: url, isMainFrame: false), .allow, raw)
        }
    }

    func testSubframeNavigationStaysInWebView() {
        let embed = URL(string: "https://example.com/embed")!
        XCTAssertEqual(URLPolicy.accountIntent(for: embed, isMainFrame: false), .allow)
        XCTAssertEqual(
            URLPolicy.accountIntent(for: URL(string: "about:blank")!, isMainFrame: false),
            .allow
        )
    }

    func testAboutBlankIsAllowedInMainFrame() {
        XCTAssertEqual(
            URLPolicy.accountIntent(for: URL(string: "about:blank")!, isMainFrame: true),
            .allow
        )
    }

    func testBlobSubframeFromAllowedOriginIsAllowed() {
        let url = URL(string: "blob:https://muse.ai/eb86ae90-fc55-4900-a4d5-9e942bf53746")!
        XCTAssertEqual(URLPolicy.accountIntent(for: url, isMainFrame: false), .allow)
    }

    func testBlobMainFrameIsBlocked() {
        let url = URL(string: "blob:https://muse.ai/eb86ae90-fc55-4900-a4d5-9e942bf53746")!
        XCTAssertEqual(URLPolicy.accountIntent(for: url, isMainFrame: true), .block)
    }

    func testBlobSubframeFromExternalOriginIsBlocked() {
        let url = URL(string: "blob:https://example.com/abc")!
        XCTAssertEqual(URLPolicy.accountIntent(for: url, isMainFrame: false), .block)
        XCTAssertEqual(
            URLPolicy.accountIntent(for: URL(string: "blob:null/abc")!, isMainFrame: false),
            .block
        )
    }

    func testUnsafeSchemesAreBlockedInAnyFrame() {
        let blocked = [
            "javascript:alert(1)",
            "file:///tmp/example.html",
            "data:text/html,example",
            "ftp://example.com/file",
        ]

        for isMainFrame in [true, false] {
            for raw in blocked {
                XCTAssertEqual(
                    URLPolicy.accountIntent(for: URL(string: raw)!, isMainFrame: isMainFrame),
                    .block,
                    raw
                )
            }
        }
    }
}
