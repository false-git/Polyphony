import WebKit
import XCTest
@testable import Polyphony

final class PopupNavigationPolicyTests: XCTestCase {
    func testAboutBlankIsCandidateForAnyNavigationType() {
        let url = URL(string: "about:blank")!

        for navigationType: WKNavigationType in [.linkActivated, .formSubmitted, .other, .reload] {
            XCTAssertTrue(
                PopupNavigationPolicy.isPopupCandidate(url: url, navigationType: navigationType),
                "\(navigationType)"
            )
        }
    }

    func testMissingURLIsTreatedAsAboutBlank() {
        XCTAssertTrue(
            PopupNavigationPolicy.isPopupCandidate(url: nil, navigationType: .linkActivated)
        )
    }

    func testScriptInitiatedHTTPSIsCandidateForAnyHost() {
        let urls = [
            "https://muse.ai/",
            "https://agent.meta.ai/oauth",
            "https://example.com/path",
        ]

        for raw in urls {
            XCTAssertTrue(
                PopupNavigationPolicy.isPopupCandidate(
                    url: URL(string: raw)!,
                    navigationType: .other
                ),
                raw
            )
        }
    }

    func testScriptInitiatedHTTPIsNotCandidate() {
        XCTAssertFalse(
            PopupNavigationPolicy.isPopupCandidate(
                url: URL(string: "http://example.com/")!,
                navigationType: .other
            )
        )
    }

    func testLinkActivatedHTTPSIsNotCandidateForAccountTab() {
        XCTAssertFalse(
            PopupNavigationPolicy.isPopupCandidate(
                url: URL(string: "https://muse.ai/")!,
                navigationType: .linkActivated
            )
        )
    }

    func testNestedPopupAllowsAnyHTTPSNavigation() {
        XCTAssertTrue(
            PopupNavigationPolicy.isPopupCandidate(
                url: URL(string: "https://example.com/")!,
                navigationType: .linkActivated,
                allowsAnyHTTPSNavigation: true
            )
        )
    }

    func testDangerousSchemeIsNotCandidate() {
        let urls = [
            "javascript:alert(1)",
            "data:text/html,example",
            "file:///tmp/example.html",
            "http://example.com/",
        ]

        for raw in urls {
            XCTAssertFalse(
                PopupNavigationPolicy.isPopupCandidate(
                    url: URL(string: raw)!,
                    navigationType: .other
                ),
                raw
            )
        }
    }

    func testPopupRequiresAccountModeAndPresenter() {
        let url = URL(string: "about:blank")!

        XCTAssertTrue(
            PopupNavigationPolicy.shouldOpenPopup(
                url: url,
                navigationType: .other,
                hasPresenter: true,
                mode: .museAccount
            )
        )
        XCTAssertFalse(
            PopupNavigationPolicy.shouldOpenPopup(
                url: url,
                navigationType: .other,
                hasPresenter: false,
                mode: .museAccount
            )
        )
        XCTAssertFalse(
            PopupNavigationPolicy.shouldOpenPopup(
                url: url,
                navigationType: .other,
                hasPresenter: true,
                mode: .browser
            )
        )
    }

    func testPopupAllowsAboutBlank() {
        XCTAssertEqual(
            PopupNavigationPolicy.decision(for: URL(string: "about:blank")!, isMainFrame: true),
            .allow
        )
        XCTAssertEqual(
            PopupNavigationPolicy.decision(for: URL(string: "about:blank")!, isMainFrame: false),
            .allow
        )
    }

    func testPopupMainFrameAllowsAnyHTTPSHost() {
        let urls = [
            "https://muse.ai/",
            "https://agent.meta.ai/oauth",
            "https://example.com/login",
        ]

        for raw in urls {
            XCTAssertEqual(
                PopupNavigationPolicy.decision(for: URL(string: raw)!, isMainFrame: true),
                .allow,
                raw
            )
        }
    }

    func testPopupMainFrameRejectsHTTP() {
        XCTAssertEqual(
            PopupNavigationPolicy.decision(
                for: URL(string: "http://example.com/")!,
                isMainFrame: true
            ),
            .block
        )
    }

    func testPopupSubframeAllowsHTTPAndHTTPS() {
        XCTAssertEqual(
            PopupNavigationPolicy.decision(
                for: URL(string: "https://example.com/")!,
                isMainFrame: false
            ),
            .allow
        )
        XCTAssertEqual(
            PopupNavigationPolicy.decision(
                for: URL(string: "http://example.com/")!,
                isMainFrame: false
            ),
            .allow
        )
    }

    func testPopupRejectsDangerousSchemesInAnyFrame() {
        let urls = [
            "javascript:alert(1)",
            "data:text/html,example",
            "file:///tmp/example.html",
            "ftp://example.com/file",
        ]

        for isMainFrame in [true, false] {
            for raw in urls {
                XCTAssertEqual(
                    PopupNavigationPolicy.decision(
                        for: URL(string: raw)!,
                        isMainFrame: isMainFrame
                    ),
                    .block,
                    raw
                )
            }
        }
    }

    func testPopupAllowsBlobSubframeFromWebOriginOnly() {
        XCTAssertEqual(
            PopupNavigationPolicy.decision(
                for: URL(string: "blob:https://muse.ai/abc")!,
                isMainFrame: false
            ),
            .allow
        )
        XCTAssertEqual(
            PopupNavigationPolicy.decision(
                for: URL(string: "blob:http://example.com/abc")!,
                isMainFrame: false
            ),
            .allow
        )
        XCTAssertEqual(
            PopupNavigationPolicy.decision(
                for: URL(string: "blob:https://muse.ai/abc")!,
                isMainFrame: true
            ),
            .block
        )
        XCTAssertEqual(
            PopupNavigationPolicy.decision(
                for: URL(string: "blob:ftp://example.com/abc")!,
                isMainFrame: false
            ),
            .block
        )
    }

    func testPopupDepthLimitIsThree() {
        XCTAssertTrue(PopupNavigationPolicy.canCreatePopup(atDepth: 1))
        XCTAssertTrue(PopupNavigationPolicy.canCreatePopup(atDepth: 2))
        XCTAssertTrue(PopupNavigationPolicy.canCreatePopup(atDepth: 3))
        XCTAssertFalse(PopupNavigationPolicy.canCreatePopup(atDepth: 4))
        XCTAssertFalse(PopupNavigationPolicy.canCreatePopup(atDepth: 0))
    }
}
