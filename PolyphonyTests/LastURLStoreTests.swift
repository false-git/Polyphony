import XCTest
@testable import Polyphony

final class LastURLStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var store: LastURLStore!

    override func setUp() {
        super.setUp()
        suiteName = "net.wizard-limit.polyphony.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
        store = LastURLStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        store = nil
        super.tearDown()
    }

    func testSavesAndLoadsURLPerAccount() {
        let firstID = UUID()
        let secondID = UUID()
        let firstURL = URL(string: "https://muse.ai/videos/1?tab=all#top")!
        let secondURL = URL(string: "https://www.muse.ai/library")!

        store.setLastURL(firstURL, for: firstID)
        store.setLastURL(secondURL, for: secondID)

        XCTAssertEqual(store.lastURL(for: firstID), firstURL)
        XCTAssertEqual(store.lastURL(for: secondID), secondURL)
        XCTAssertNotEqual(store.lastURL(for: firstID), store.lastURL(for: secondID))
    }

    func testRejectsAuthLoginAndExternalURLs() {
        let id = UUID()
        let rejected = [
            "https://auth.muse.ai/",
            "https://muse.ai/login",
            "https://muse.ai/auth/callback",
            "https://muse.ai/api/logout",
            "https://www.facebook.com/",
            "https://auth.meta.com/",
            "https://example.com/",
            "http://example.com/",
            "javascript:alert(1)",
            "file:///tmp/example.html",
            "about:blank",
        ]

        for raw in rejected {
            let url = URL(string: raw)!
            XCTAssertFalse(URLRestorePolicy.isRestorable(url), raw)
            store.setLastURL(url, for: id)
            XCTAssertNil(store.lastURL(for: id), raw)
        }
    }

    func testAllowsMusePages() {
        let allowed = [
            "https://muse.ai/",
            "https://www.muse.ai/videos/123",
            "https://studio.muse.ai/project/1",
            "http://muse.ai/",
        ]

        for raw in allowed {
            XCTAssertTrue(URLRestorePolicy.isRestorable(URL(string: raw)!), raw)
        }
    }

    func testRejectsTooLongURL() {
        let id = UUID()
        let longURL = URL(string: "https://muse.ai/" + String(repeating: "a", count: 2100))!

        XCTAssertFalse(URLRestorePolicy.isRestorable(longURL))
        store.setLastURL(longURL, for: id)
        XCTAssertNil(store.lastURL(for: id))
    }

    func testInvalidStoredValueFallsBackToNil() {
        let id = UUID()
        let key = LastURLStore.keyPrefix + id.uuidString
        defaults.set("https://example.com/", forKey: key)

        XCTAssertNil(store.lastURL(for: id))
    }

    func testInvalidSaveKeepsPreviousValidURL() {
        let id = UUID()
        let valid = URL(string: "https://muse.ai/videos/1")!
        store.setLastURL(valid, for: id)

        store.setLastURL(URL(string: "https://example.com/")!, for: id)

        XCTAssertEqual(store.lastURL(for: id), valid)
    }

    func testRemoveDeletesOnlyTargetAccount() {
        let firstID = UUID()
        let secondID = UUID()
        store.setLastURL(URL(string: "https://muse.ai/one")!, for: firstID)
        store.setLastURL(URL(string: "https://muse.ai/two")!, for: secondID)

        store.removeLastURL(for: firstID)

        XCTAssertNil(store.lastURL(for: firstID))
        XCTAssertNotNil(store.lastURL(for: secondID))
    }
}
