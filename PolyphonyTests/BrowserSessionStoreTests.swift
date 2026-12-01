import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class BrowserSessionStoreTests: XCTestCase {
    func testBrowserSessionsShareDefaultDataStore() {
        withDefaults { defaults in
            let lastURLStore = BrowserLastURLStore(defaults: defaults)
            let store = BrowserSessionStore(lastURLStore: lastURLStore)

            let first = store.session(for: UUID())
            let second = store.session(for: UUID())

            XCTAssertEqual(first.model.mode, .browser)
            XCTAssertEqual(second.model.mode, .browser)
            XCTAssertTrue(first.model.dataStore === WKWebsiteDataStore.default())
            XCTAssertTrue(second.model.dataStore === WKWebsiteDataStore.default())
            XCTAssertTrue(first.model.dataStore === second.model.dataStore)
            XCTAssertEqual(store.retainedSessionCount, 2)
        }
    }

    func testBrowserModeDoesNotInjectMuseTextInputScript() {
        let browserModel = WebViewModel(
            dataStore: WKWebsiteDataStore.default(),
            mode: .browser
        )
        let museModel = WebViewModel(
            dataStore: WKWebsiteDataStore.default(),
            mode: .museAccount
        )

        XCTAssertTrue(browserModel.webView.configuration.userContentController.userScripts.isEmpty)
        XCTAssertEqual(museModel.webView.configuration.userContentController.userScripts.count, 1)
    }

    func testRecreateSessionKeepsURLAndCreatesNewModel() {
        withDefaults { defaults in
            let lastURLStore = BrowserLastURLStore(defaults: defaults)
            let store = BrowserSessionStore(lastURLStore: lastURLStore)
            let id = UUID()
            let url = URL(string: "https://example.com/start")!

            lastURLStore.setLastURL(url, for: id)
            let old = store.session(for: id)
            let recreated = store.recreateSession(for: id, url: url)

            XCTAssertFalse(old.model === recreated.model)
            XCTAssertEqual(store.retainedSessionCount, 1)
            XCTAssertEqual(lastURLStore.lastURL(for: id), url)
        }
    }

    func testRemoveSessionClearsLastURL() {
        withDefaults { defaults in
            let lastURLStore = BrowserLastURLStore(defaults: defaults)
            let store = BrowserSessionStore(lastURLStore: lastURLStore)
            let id = UUID()
            let url = URL(string: "https://example.com/start")!

            lastURLStore.setLastURL(url, for: id)
            XCTAssertNil(store.removeSession(for: id))
            XCTAssertNil(lastURLStore.lastURL(for: id))

            _ = store.session(for: id)
            lastURLStore.setLastURL(url, for: id)
            XCTAssertNotNil(store.removeSession(for: id))
            XCTAssertNil(lastURLStore.lastURL(for: id))
        }
    }

    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let suiteName = "net.wizard-limit.polyphony.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }
        body(defaults)
    }
}
