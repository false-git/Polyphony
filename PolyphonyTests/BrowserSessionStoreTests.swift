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

    func testModesInjectExpectedScripts() {
        let browserModel = WebViewModel(
            dataStore: WKWebsiteDataStore.default(),
            mode: .browser
        )
        let museModel = WebViewModel(
            dataStore: WKWebsiteDataStore.default(),
            mode: .museAccount
        )

        // 入力スクリプト + タイトル監視。Muse だけ動画 poster 非表示の CSS、
        // 範囲選択コピーの Markdown 変換、htmlpreview iframe のスクロール
        // 領域を再登録する nudge、タイムラインの scroll anchoring 無効化
        // （macOS のみ）を追加する。
        XCTAssertEqual(browserModel.webView.configuration.userContentController.userScripts.count, 2)
        #if os(macOS)
        XCTAssertEqual(museModel.webView.configuration.userContentController.userScripts.count, 6)
        #else
        XCTAssertEqual(museModel.webView.configuration.userContentController.userScripts.count, 5)
        #endif
    }

    func testEnterNewlineSettingAppliesToBrowserSessions() {
        withDefaults { defaults in
            let lastURLStore = BrowserLastURLStore(defaults: defaults)
            let store = BrowserSessionStore(lastURLStore: lastURLStore)
            store.setEnterNewlineEnabled(false)

            let first = store.session(for: UUID())
            XCTAssertFalse(first.model.isEnterNewlineEnabled)

            let second = store.session(for: UUID())
            XCTAssertFalse(second.model.isEnterNewlineEnabled)

            store.setEnterNewlineEnabled(true)
            XCTAssertTrue(first.model.isEnterNewlineEnabled)
            XCTAssertTrue(second.model.isEnterNewlineEnabled)
        }
    }

    func testTitleChangeHandlerReceivesInitialAndChangedTitle() async throws {
        let suiteName = "net.wizard-limit.polyphony.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let lastURLStore = BrowserLastURLStore(defaults: defaults)
        let store = BrowserSessionStore(lastURLStore: lastURLStore)
        let id = UUID()
        var titles: [String?] = []

        store.setTitleChangeHandler { _, title in
            titles.append(title)
        }

        let session = store.session(for: id)
        session.model.webView.loadHTMLString(
            "<html><head><title>First</title></head><body><textarea></textarea></body></html>",
            baseURL: URL(string: "https://example.com/")!
        )

        let sawFirst = await waitUntil { session.model.pageTitle == "First" }
        XCTAssertTrue(sawFirst)
        XCTAssertEqual(session.model.pageTitle, "First")

        try await session.model.webView.evaluateJavaScript("document.title = 'Second'")
        let sawSecond = await waitUntil { session.model.pageTitle == "Second" }
        XCTAssertTrue(sawSecond)
        XCTAssertEqual(session.model.pageTitle, "Second")
        XCTAssertTrue(titles.contains("First"))
        XCTAssertTrue(titles.contains("Second"))
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        _ condition: @escaping @MainActor () -> Bool
    ) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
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
