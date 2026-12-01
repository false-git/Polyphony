import XCTest
@testable import Polyphony

final class BrowserTabStoreTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "net.wizard-limit.polyphony.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    func testStartsEmptyWithoutAutoCreatingTabs() {
        let store = BrowserTabStore(defaults: defaults)

        XCTAssertTrue(store.tabs.isEmpty)
        XCTAssertNil(store.selectedTabID)
        XCTAssertNil(store.currentTab)

        let reloaded = BrowserTabStore(defaults: defaults)
        XCTAssertTrue(reloaded.tabs.isEmpty)
        XCTAssertNil(reloaded.selectedTabID)
    }

    func testAddsMultipleTabsAndSelectsNewest() {
        let store = BrowserTabStore(defaults: defaults)
        let first = store.add()
        let second = store.add()

        XCTAssertEqual(store.tabs.map(\.id), [first.id, second.id])
        XCTAssertEqual(store.selectedTabID, second.id)

        let reloaded = BrowserTabStore(defaults: defaults)
        XCTAssertEqual(reloaded.tabs.map(\.id), [first.id, second.id])
        XCTAssertEqual(reloaded.selectedTabID, second.id)
    }

    func testEnsureAtLeastOneTabCreatesOnlyWhenEmpty() {
        let store = BrowserTabStore(defaults: defaults)
        XCTAssertNotNil(store.ensureAtLeastOneTab())
        XCTAssertEqual(store.tabs.count, 1)
        XCTAssertEqual(store.selectedTabID, store.tabs.first?.id)

        XCTAssertNil(store.ensureAtLeastOneTab())
        XCTAssertEqual(store.tabs.count, 1)

        let existing = store.tabs[0]
        XCTAssertNil(store.ensureAtLeastOneTab())
        XCTAssertEqual(store.tabs.map(\.id), [existing.id])

        let reloaded = BrowserTabStore(defaults: defaults)
        XCTAssertEqual(reloaded.tabs.map(\.id), [existing.id])
    }

    func testTitlePersistsAndEmptyTitleFallsBackToNil() {
        let store = BrowserTabStore(defaults: defaults)
        let tab = store.add()

        store.updateTitle("Example Page", for: tab.id)
        XCTAssertEqual(store.tabs.first?.title, "Example Page")

        let reloaded = BrowserTabStore(defaults: defaults)
        XCTAssertEqual(reloaded.tabs.first?.title, "Example Page")

        store.updateTitle("   ", for: tab.id)
        XCTAssertNil(store.tabs.first?.title)

        let reloadedAgain = BrowserTabStore(defaults: defaults)
        XCTAssertNil(reloadedAgain.tabs.first?.title)
    }

    func testDisplayTitleUsesTitleOrBrowserNumberFallback() {
        let tab = BrowserTab(id: UUID(), createdAt: Date())
        XCTAssertEqual(tab.displayTitle(fallbackIndex: 0), "ブラウザ 1")

        var titled = tab
        titled.title = "Example Page"
        XCTAssertEqual(titled.displayTitle(fallbackIndex: 2), "Example Page")

        titled.title = "   "
        XCTAssertEqual(titled.displayTitle(fallbackIndex: 2), "ブラウザ 3")
    }

    func testSelectPersistsAndIgnoresUnknownIdentifier() {
        let store = BrowserTabStore(defaults: defaults)
        let first = store.add()
        let second = store.add()

        store.select(id: first.id)
        XCTAssertEqual(store.selectedTabID, first.id)

        store.select(id: UUID())
        XCTAssertEqual(store.selectedTabID, first.id)

        let reloaded = BrowserTabStore(defaults: defaults)
        XCTAssertEqual(reloaded.selectedTabID, first.id)
        XCTAssertEqual(reloaded.tabs.count, 2)
    }

    func testCloseSelectedTabFallsBackToNextThenPrevious() {
        let store = BrowserTabStore(defaults: defaults)
        let first = store.add()
        let second = store.add()
        let third = store.add()

        store.select(id: second.id)
        XCTAssertEqual(store.close(id: second.id), .removed)
        XCTAssertEqual(store.selectedTabID, third.id)

        XCTAssertEqual(store.close(id: third.id), .removed)
        XCTAssertEqual(store.selectedTabID, first.id)
    }

    func testCloseLastTabCreatesAndSelectsEmptyReplacement() {
        let store = BrowserTabStore(defaults: defaults)
        let only = store.add()
        store.updateTitle("Only Tab", for: only.id)

        let result = store.close(id: only.id)

        guard case .replacedWithEmpty(let replacement) = result else {
            return XCTFail("expected empty replacement tab")
        }
        XCTAssertNotEqual(replacement.id, only.id)
        XCTAssertNil(replacement.title)
        XCTAssertEqual(store.tabs.map(\.id), [replacement.id])
        XCTAssertEqual(store.selectedTabID, replacement.id)

        let reloaded = BrowserTabStore(defaults: defaults)
        XCTAssertEqual(reloaded.tabs.map(\.id), [replacement.id])
        XCTAssertEqual(reloaded.selectedTabID, replacement.id)
    }

    func testCloseNonSelectedTabKeepsSelection() {
        let store = BrowserTabStore(defaults: defaults)
        let first = store.add()
        let second = store.add()
        let third = store.add()

        store.select(id: second.id)
        XCTAssertEqual(store.close(id: first.id), .removed)
        XCTAssertEqual(store.selectedTabID, second.id)
        XCTAssertEqual(store.tabs.map(\.id), [second.id, third.id])
    }

    func testInvalidStoredSelectionFallsBackToFirstTab() throws {
        let tab = BrowserTab(id: UUID(), createdAt: Date())
        defaults.set(try JSONEncoder().encode([tab]), forKey: BrowserTabStore.Key.tabs)
        defaults.set(UUID().uuidString, forKey: BrowserTabStore.Key.selectedTabID)

        let store = BrowserTabStore(defaults: defaults)

        XCTAssertEqual(store.tabs, [tab])
        XCTAssertEqual(store.selectedTabID, tab.id)
    }

    func testUnreadableTabsAreBackedUpAndDoNotCreateTabs() {
        let unreadable = Data("not json".utf8)
        defaults.set(unreadable, forKey: BrowserTabStore.Key.tabs)

        let store = BrowserTabStore(defaults: defaults)

        XCTAssertTrue(store.tabs.isEmpty)
        XCTAssertNil(store.selectedTabID)
        let backupKey = defaults.dictionaryRepresentation().keys.first {
            $0.hasPrefix(BrowserTabStore.Key.unreadableTabsPrefix)
        }
        XCTAssertNotNil(backupKey)
        XCTAssertEqual(backupKey.flatMap { defaults.data(forKey: $0) }, unreadable)
        XCTAssertEqual(defaults.data(forKey: BrowserTabStore.Key.tabs), unreadable)
    }

    func testBrowserTabsDoNotCountAgainstAccountLimit() throws {
        let accounts = AccountStore(defaults: defaults)
        for index in 2...5 {
            try accounts.add(displayName: "アカウント \(index)", email: nil)
        }
        XCTAssertEqual(accounts.accounts.count, AccountStore.maxAccounts)
        XCTAssertFalse(accounts.canAddAccount)

        let browserTabs = BrowserTabStore(defaults: defaults)
        for _ in 0..<8 {
            browserTabs.add()
        }

        XCTAssertEqual(accounts.accounts.count, AccountStore.maxAccounts)
        XCTAssertEqual(browserTabs.tabs.count, 8)
    }
}
