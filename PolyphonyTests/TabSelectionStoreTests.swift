import XCTest
@testable import Polyphony

final class TabSelectionStoreTests: XCTestCase {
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

    func testSelectPersistsAccountAndBrowser() {
        let accountID = UUID()
        let browserID = UUID()

        let store = TabSelectionStore(defaults: defaults)
        store.select(.account(accountID))
        XCTAssertTrue(store.isAccountActive)

        let reloaded = TabSelectionStore(defaults: defaults)
        XCTAssertEqual(reloaded.active, .account(accountID))
        XCTAssertTrue(reloaded.isAccountActive)

        reloaded.select(.browser(browserID))
        let reloadedAgain = TabSelectionStore(defaults: defaults)
        XCTAssertEqual(reloadedAgain.active, .browser(browserID))
        XCTAssertFalse(reloadedAgain.isAccountActive)
    }

    func testReconcileKeepsValidActiveTab() {
        let account = makeAccount(name: "A")
        let store = TabSelectionStore(defaults: defaults)
        store.select(.account(account.id))

        store.reconcile(
            accounts: [account],
            selectedAccountID: UUID(),
            browserTabs: [],
            selectedBrowserTabID: nil
        )

        XCTAssertEqual(store.active, .account(account.id))
    }

    func testReconcileFallsBackToSelectedAccount() {
        let first = makeAccount(name: "A")
        let second = makeAccount(name: "B")
        let store = TabSelectionStore(defaults: defaults)

        store.reconcile(
            accounts: [first, second],
            selectedAccountID: second.id,
            browserTabs: [],
            selectedBrowserTabID: nil
        )

        XCTAssertEqual(store.active, .account(second.id))
    }

    func testReconcileFallsBackToFirstAccountWhenSelectionIsMissing() {
        let account = makeAccount(name: "A")
        let store = TabSelectionStore(defaults: defaults)

        store.reconcile(
            accounts: [account],
            selectedAccountID: UUID(),
            browserTabs: [],
            selectedBrowserTabID: nil
        )

        XCTAssertEqual(store.active, .account(account.id))
    }

    func testReconcileFallsBackToBrowserWhenNoAccountsExist() {
        let browser = makeBrowserTab()
        let store = TabSelectionStore(defaults: defaults)

        store.reconcile(
            accounts: [],
            selectedAccountID: nil,
            browserTabs: [browser],
            selectedBrowserTabID: browser.id
        )

        XCTAssertEqual(store.active, .browser(browser.id))
    }

    func testReconcileInvalidBrowserFallsBackToAccount() {
        let account = makeAccount(name: "A")
        let store = TabSelectionStore(defaults: defaults)
        store.select(.browser(UUID()))

        store.reconcile(
            accounts: [account],
            selectedAccountID: account.id,
            browserTabs: [],
            selectedBrowserTabID: nil
        )

        XCTAssertEqual(store.active, .account(account.id))
    }

    func testReconcileClearsSelectionWhenNothingExists() {
        let store = TabSelectionStore(defaults: defaults)
        store.select(.account(UUID()))

        store.reconcile(
            accounts: [],
            selectedAccountID: nil,
            browserTabs: [],
            selectedBrowserTabID: nil
        )

        XCTAssertNil(store.active)
        XCTAssertNil(defaults.string(forKey: TabSelectionStore.Key.activeTab))
    }

    private func makeAccount(name: String) -> Account {
        Account(id: UUID(), displayName: name, email: nil, createdAt: Date())
    }

    private func makeBrowserTab() -> BrowserTab {
        BrowserTab(id: UUID(), createdAt: Date())
    }
}
