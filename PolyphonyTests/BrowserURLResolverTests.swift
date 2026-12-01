import XCTest
@testable import Polyphony

final class BrowserURLResolverTests: XCTestCase {
    func testAddsHTTPSWhenSchemeIsMissing() {
        XCTAssertEqual(resolve("example.com"), "https://example.com")
        XCTAssertEqual(resolve("  example.com/path?q=1  "), "https://example.com/path?q=1")
        XCTAssertEqual(resolve("localhost:3000"), "https://localhost:3000")
        XCTAssertEqual(resolve("www.example.com/a#b"), "https://www.example.com/a#b")
    }

    func testKeepsHTTPAndHTTPS() {
        XCTAssertEqual(resolve("http://example.com/a"), "http://example.com/a")
        XCTAssertEqual(resolve("https://example.com/a"), "https://example.com/a")
    }

    func testRejectsInvalidInputs() {
        let invalid = [
            "",
            "   ",
            "ftp://example.com/file",
            "file:///tmp/example.html",
            "javascript:alert(1)",
            "mailto:user@example.com",
            "about:blank",
            "https://",
            "http://",
            "https://exa mple.com",
            "example.com:bad",
        ]

        for input in invalid {
            XCTAssertNil(BrowserURLResolver.resolve(input), input)
        }
    }

    func testRejectsTooLongInput() {
        let input = "example.com/" + String(repeating: "a", count: BrowserURLResolver.maxURLLength)
        XCTAssertNil(BrowserURLResolver.resolve(input))
    }

    func testBrowserRestorePolicyAllowsOnlyWebURLs() {
        XCTAssertTrue(BrowserURLRestorePolicy.isRestorable(URL(string: "https://example.com/")!))
        XCTAssertTrue(BrowserURLRestorePolicy.isRestorable(URL(string: "http://example.com/")!))
        XCTAssertFalse(BrowserURLRestorePolicy.isRestorable(URL(string: "about:blank")!))
        XCTAssertFalse(BrowserURLRestorePolicy.isRestorable(URL(string: "file:///tmp/example.html")!))
        XCTAssertFalse(BrowserURLRestorePolicy.isRestorable(URL(string: "javascript:alert(1)")!))
        XCTAssertFalse(BrowserURLRestorePolicy.isRestorable(URL(string: "ftp://example.com/")!))

        let longURL = URL(
            string: "https://example.com/" + String(repeating: "a", count: BrowserURLRestorePolicy.maxURLLength)
        )!
        XCTAssertFalse(BrowserURLRestorePolicy.isRestorable(longURL))
    }

    func testBrowserNavigationPolicyAllowsWebPagesAndBlank() {
        XCTAssertTrue(BrowserNavigationPolicy.isAllowed(URL(string: "https://example.com/")!))
        XCTAssertTrue(BrowserNavigationPolicy.isAllowed(URL(string: "http://example.com/")!))
        XCTAssertTrue(BrowserNavigationPolicy.isAllowed(URL(string: "about:blank")!))
        XCTAssertFalse(BrowserNavigationPolicy.isAllowed(URL(string: "about:settings")!))
        XCTAssertFalse(BrowserNavigationPolicy.isAllowed(URL(string: "file:///tmp/example.html")!))
        XCTAssertFalse(BrowserNavigationPolicy.isAllowed(URL(string: "javascript:alert(1)")!))
        XCTAssertFalse(BrowserNavigationPolicy.isAllowed(URL(string: "ftp://example.com/")!))
        XCTAssertTrue(BrowserNavigationPolicy.isAllowed(URL(string: "blob:https://example.com/abc")!))
        XCTAssertTrue(BrowserNavigationPolicy.isAllowed(URL(string: "blob:http://example.com/abc")!))
        XCTAssertFalse(BrowserNavigationPolicy.isAllowed(URL(string: "blob:null/abc")!))
        XCTAssertFalse(BrowserNavigationPolicy.isAllowed(URL(string: "blob:file:///tmp/abc")!))
    }

    private func resolve(_ input: String) -> String? {
        BrowserURLResolver.resolve(input)?.absoluteString
    }
}
