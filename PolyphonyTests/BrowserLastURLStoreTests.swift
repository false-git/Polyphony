import XCTest
@testable import Polyphony

final class BrowserLastURLStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var store: BrowserLastURLStore!

    override func setUp() {
        super.setUp()
        suiteName = "net.wizard-limit.polyphony.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        store = BrowserLastURLStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        store = nil
        super.tearDown()
    }

    func testSavesAndLoadsURLPerTab() {
        let firstID = UUID()
        let secondID = UUID()
        let firstURL = URL(string: "https://example.com/news?q=1#top")!
        let secondURL = URL(string: "https://news.ycombinator.com/item?id=1")!

        store.setLastURL(firstURL, for: firstID)
        store.setLastURL(secondURL, for: secondID)

        XCTAssertEqual(store.lastURL(for: firstID), firstURL)
        XCTAssertEqual(store.lastURL(for: secondID), secondURL)
        XCTAssertNotEqual(store.lastURL(for: firstID), store.lastURL(for: secondID))
    }

    func testRejectsNonWebURLs() {
        let id = UUID()
        let rejected = [
            "about:blank",
            "file:///tmp/example.html",
            "javascript:alert(1)",
            "ftp://example.com/file",
        ]

        for raw in rejected {
            let url = URL(string: raw)!
            XCTAssertFalse(BrowserURLRestorePolicy.isRestorable(url), raw)
            store.setLastURL(url, for: id)
            XCTAssertNil(store.lastURL(for: id), raw)
        }
    }

    func testRejectsTooLongURL() {
        let id = UUID()
        let longURL = URL(
            string: "https://example.com/" + String(repeating: "a", count: BrowserURLRestorePolicy.maxURLLength)
        )!

        XCTAssertFalse(BrowserURLRestorePolicy.isRestorable(longURL))
        store.setLastURL(longURL, for: id)
        XCTAssertNil(store.lastURL(for: id))
    }

    func testInvalidStoredValueFallsBackToNil() {
        let id = UUID()
        let key = BrowserLastURLStore.keyPrefix + id.uuidString
        defaults.set("javascript:alert(1)", forKey: key)

        XCTAssertNil(store.lastURL(for: id))
    }

    func testInvalidSaveKeepsPreviousValidURL() {
        let id = UUID()
        let valid = URL(string: "https://example.com/start")!
        store.setLastURL(valid, for: id)

        store.setLastURL(URL(string: "about:blank")!, for: id)

        XCTAssertEqual(store.lastURL(for: id), valid)
    }

    func testRemoveDeletesOnlyTargetTab() {
        let firstID = UUID()
        let secondID = UUID()
        store.setLastURL(URL(string: "https://example.com/one")!, for: firstID)
        store.setLastURL(URL(string: "https://example.com/two")!, for: secondID)

        store.removeLastURL(for: firstID)

        XCTAssertNil(store.lastURL(for: firstID))
        XCTAssertNotNil(store.lastURL(for: secondID))
    }
}
