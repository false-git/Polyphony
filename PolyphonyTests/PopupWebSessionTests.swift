import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class PopupWebSessionTests: XCTestCase {
    private var createdStoreIDs: [UUID] = []

    override func tearDown() async throws {
        for id in createdStoreIDs {
            try? await WKWebsiteDataStore.remove(forIdentifier: id)
        }
        createdStoreIDs.removeAll()
        try await super.tearDown()
    }

    func testInheritsParentDataStoreAndDropsParentScripts() {
        let (configuration, id) = makeConfiguration(withUserScript: true)
        let host = TestPopupHost()
        let presenter = TestPopupPresenter()

        let session = PopupWebSession(
            configuration: configuration,
            parent: host,
            depth: 1,
            presenter: presenter,
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertEqual(session.webView.configuration.websiteDataStore.identifier, id)
        XCTAssertTrue(
            session.webView.configuration.userContentController.userScripts.isEmpty
        )
    }

    func testCloseIsIdempotentAndDetachesFromParent() {
        let (session, host, presenter) = makeSession()
        host.attachPopup(session)

        session.close(reason: .user)

        XCTAssertTrue(session.isClosed)
        XCTAssertEqual(session.closeReason, .user)
        XCTAssertNil(host.popups[session.id])
        XCTAssertNil(session.webView.navigationDelegate)
        XCTAssertNil(session.webView.uiDelegate)
        XCTAssertEqual(presenter.dismissed.count, 1)

        session.close(reason: .parentClosed)

        XCTAssertEqual(session.closeReason, .user)
        XCTAssertEqual(presenter.dismissed.count, 1)
    }

    func testWebViewDidCloseClosesAsPageClosed() {
        let (session, host, presenter) = makeSession()
        host.attachPopup(session)

        session.webViewDidClose(session.webView)

        XCTAssertTrue(session.isClosed)
        XCTAssertEqual(session.closeReason, .pageClosed)
        XCTAssertNil(host.popups[session.id])
        XCTAssertEqual(presenter.dismissed.count, 1)
    }

    func testClosingParentClosesChildren() {
        let (parentSession, _, presenter) = makeSession(depth: 1)
        let (childConfiguration, _) = makeConfiguration()
        let childWebView = parentSession.makeChildPopupIfNeeded(
            url: URL(string: "https://example.com/oauth")!,
            navigationType: .other,
            configuration: childConfiguration,
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNotNil(childWebView)
        XCTAssertEqual(parentSession.popupCount, 1)
        XCTAssertEqual(presenter.presented.count, 1)

        parentSession.close(reason: .parentClosed)

        XCTAssertEqual(parentSession.popupCount, 0)
        XCTAssertEqual(presenter.dismissed.count, 2)
    }

    func testParentHostWebViewForTopLevelPopupIsHostWebView() {
        let (session, host, _) = makeSession()

        XCTAssertTrue(session.parentHostWebView === host.hostWebView)
        XCTAssertFalse(session.parentHostWebView === session.webView)
    }

    func testParentHostWebViewForNestedPopupIsParentPopupWebView() {
        let (parentSession, _, presenter) = makeSession(depth: 1)
        let (childConfiguration, _) = makeConfiguration()
        let childWebView = parentSession.makeChildPopupIfNeeded(
            url: URL(string: "https://example.com/oauth")!,
            navigationType: .other,
            configuration: childConfiguration,
            windowFeatures: WKWindowFeatures()
        )

        guard let childSession = presenter.presented.first else {
            return XCTFail("child popup was not presented")
        }
        XCTAssertTrue(childWebView === childSession.webView)
        XCTAssertTrue(childSession.parentHostWebView === parentSession.webView)
        XCTAssertFalse(childSession.parentHostWebView === childSession.webView)
    }

    func testHostWebViewStillReturnsSessionOwnWebView() {
        let (session, host, _) = makeSession()

        XCTAssertTrue(session.hostWebView === session.webView)
        XCTAssertFalse(session.hostWebView === host.hostWebView)

        let (parentSession, _, presenter) = makeSession(depth: 1)
        let (childConfiguration, _) = makeConfiguration()
        _ = parentSession.makeChildPopupIfNeeded(
            url: URL(string: "https://example.com/oauth")!,
            navigationType: .other,
            configuration: childConfiguration,
            windowFeatures: WKWindowFeatures()
        )

        guard let childSession = presenter.presented.first else {
            return XCTFail("child popup was not presented")
        }
        XCTAssertTrue(childSession.hostWebView === childSession.webView)
        XCTAssertFalse(childSession.hostWebView === parentSession.webView)
    }

    func testNestedDepthLimitPreventsChildCreation() {
        let (session, _, presenter) = makeSession(depth: PopupNavigationPolicy.maximumDepth)
        let (childConfiguration, _) = makeConfiguration()

        let childWebView = session.makeChildPopupIfNeeded(
            url: URL(string: "about:blank")!,
            navigationType: .other,
            configuration: childConfiguration,
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNil(childWebView)
        XCTAssertEqual(session.popupCount, 0)
        XCTAssertTrue(presenter.presented.isEmpty)
    }

    func testMetadataFallsBackFromTitleToHostToConnectionLabel() {
        let (session, _, _) = makeSession()

        XCTAssertEqual(session.displayTitle, "接続")
        XCTAssertNil(session.hostDisplay)

        session.updateMetadata(
            title: "   ",
            url: URL(string: "https://example.com/path?q=1")!
        )
        XCTAssertEqual(session.hostDisplay, "example.com")
        XCTAssertEqual(session.displayTitle, "example.com")

        session.updateMetadata(
            title: "Sign in",
            url: URL(string: "https://example.com/path?q=1")!
        )
        XCTAssertEqual(session.displayTitle, "Sign in")
        XCTAssertEqual(session.hostDisplay, "example.com")

        session.updateMetadata(title: nil, url: URL(string: "about:blank")!)
        XCTAssertNil(session.hostDisplay)
        XCTAssertEqual(session.displayTitle, "接続")
    }

    private func makeSession(
        depth: Int = 1
    ) -> (PopupWebSession, TestPopupHost, TestPopupPresenter) {
        let (configuration, _) = makeConfiguration()
        let host = TestPopupHost()
        let presenter = TestPopupPresenter()
        let session = PopupWebSession(
            configuration: configuration,
            parent: host,
            depth: depth,
            presenter: presenter,
            windowFeatures: WKWindowFeatures()
        )
        return (session, host, presenter)
    }

    private func makeConfiguration(
        withUserScript: Bool = false
    ) -> (WKWebViewConfiguration, UUID) {
        let id = UUID()
        createdStoreIDs.append(id)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: id)
        if withUserScript {
            configuration.userContentController.addUserScript(
                WKUserScript(
                    source: "window.__test = true;",
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                )
            )
        }
        return (configuration, id)
    }
}
