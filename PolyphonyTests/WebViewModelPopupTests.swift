import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class WebViewModelPopupTests: XCTestCase {
    func testAboutBlankCreatesPopupWhenPresenterIsSet() {
        let presenter = TestPopupPresenter()
        let model = makeModel(mode: .museAccount)
        model.setPopupPresenter(presenter)

        let webView = model.makePopupIfNeeded(
            url: URL(string: "about:blank")!,
            navigationType: .linkActivated,
            configuration: makeConfiguration(),
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNotNil(webView)
        XCTAssertEqual(model.popupCount, 1)
        XCTAssertEqual(presenter.presented.count, 1)
    }

    func testNilRequestIsTreatedAsAboutBlank() {
        let presenter = TestPopupPresenter()
        let model = makeModel(mode: .museAccount)
        model.setPopupPresenter(presenter)

        let webView = model.makePopupIfNeeded(
            url: nil,
            navigationType: .other,
            configuration: makeConfiguration(),
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNotNil(webView)
        XCTAssertEqual(model.popupCount, 1)
    }

    func testScriptInitiatedHTTPSOpensPopupForArbitraryHost() {
        let presenter = TestPopupPresenter()
        let model = makeModel(mode: .museAccount)
        model.setPopupPresenter(presenter)

        let webView = model.makePopupIfNeeded(
            url: URL(string: "https://agent.meta.ai/oauth")!,
            navigationType: .other,
            configuration: makeConfiguration(),
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNotNil(webView)
        XCTAssertEqual(model.popupCount, 1)
        XCTAssertEqual(presenter.presented.count, 1)
    }

    func testScriptInitiatedHTTPDoesNotOpenPopup() {
        let presenter = TestPopupPresenter()
        let model = makeModel(mode: .museAccount)
        model.setPopupPresenter(presenter)

        let webView = model.makePopupIfNeeded(
            url: URL(string: "http://example.com/")!,
            navigationType: .other,
            configuration: makeConfiguration(),
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNil(webView)
        XCTAssertEqual(model.popupCount, 0)
    }

    func testMissingPresenterReturnsNilAndDoesNotCreatePopup() {
        let model = makeModel(mode: .museAccount)

        let webView = model.makePopupIfNeeded(
            url: URL(string: "about:blank")!,
            navigationType: .other,
            configuration: makeConfiguration(),
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNil(webView)
        XCTAssertEqual(model.popupCount, 0)
    }

    func testBrowserModeDoesNotCreatePopup() {
        let presenter = TestPopupPresenter()
        let model = makeModel(mode: .browser)
        model.setPopupPresenter(presenter)

        let webView = model.makePopupIfNeeded(
            url: URL(string: "about:blank")!,
            navigationType: .other,
            configuration: makeConfiguration(),
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNil(webView)
        XCTAssertEqual(model.popupCount, 0)
        XCTAssertTrue(presenter.presented.isEmpty)
    }

    func testLinkActivatedAllowedHostIsNotPopup() {
        let presenter = TestPopupPresenter()
        let model = makeModel(mode: .museAccount)
        model.setPopupPresenter(presenter)

        let webView = model.makePopupIfNeeded(
            url: URL(string: "https://muse.ai/")!,
            navigationType: .linkActivated,
            configuration: makeConfiguration(),
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNil(webView)
        XCTAssertEqual(model.popupCount, 0)
    }

    func testLinkActivatedExternalHostIsNotPopup() {
        let presenter = TestPopupPresenter()
        let model = makeModel(mode: .museAccount)
        model.setPopupPresenter(presenter)

        let webView = model.makePopupIfNeeded(
            url: URL(string: "https://example.com/")!,
            navigationType: .linkActivated,
            configuration: makeConfiguration(),
            windowFeatures: WKWindowFeatures()
        )

        XCTAssertNil(webView)
        XCTAssertEqual(model.popupCount, 0)
    }

    private func makeModel(mode: WebViewMode) -> WebViewModel {
        WebViewModel(dataStore: WKWebsiteDataStore.default(), mode: mode)
    }

    private func makeConfiguration() -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore.default()
        return configuration
    }
}
