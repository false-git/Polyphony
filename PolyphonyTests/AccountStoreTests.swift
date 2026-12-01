import XCTest
@testable import Polyphony

final class AccountStoreTests: XCTestCase {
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

    func testFirstLaunchCreatesDefaultAccountAndSavesIdentifier() throws {
        let store = AccountStore(defaults: defaults)
        let account = try XCTUnwrap(store.currentAccount)

        XCTAssertEqual(store.accounts.count, 1)
        XCTAssertEqual(account.displayName, "アカウント 1")
        XCTAssertEqual(account.id, store.selectedAccountID)
        XCTAssertEqual(
            defaults.string(forKey: AccountStore.Key.selectedAccountID),
            account.id.uuidString
        )
        XCTAssertEqual(
            defaults.integer(forKey: AccountStore.Key.schemaVersion),
            AccountStore.currentSchemaVersion
        )
    }

    func testIdentifierIsStableAcrossLoads() throws {
        let first = try XCTUnwrap(AccountStore(defaults: defaults).currentAccount)
        let secondStore = AccountStore(defaults: defaults)
        let second = try XCTUnwrap(secondStore.currentAccount)

        XCTAssertEqual(second.id, first.id)
        XCTAssertEqual(secondStore.accounts.count, 1)
    }

    func testLoadsExistingAccountAndSelection() throws {
        let id = UUID()
        let account = Account(
            id: id,
            displayName: "既存アカウント",
            email: "user@example.com",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        defaults.set(try JSONEncoder().encode([account]), forKey: AccountStore.Key.accounts)
        defaults.set(id.uuidString, forKey: AccountStore.Key.selectedAccountID)

        let store = AccountStore(defaults: defaults)

        XCTAssertEqual(store.accounts, [account])
        XCTAssertEqual(try XCTUnwrap(store.currentAccount).id, id)
        XCTAssertEqual(try XCTUnwrap(store.currentAccount).displayName, "既存アカウント")
    }

    func testUnreadableAccountsAreBackedUpAndDoNotCreateAccount() {
        let unreadable = Data("not json".utf8)
        defaults.set(unreadable, forKey: AccountStore.Key.accounts)

        let store = AccountStore(defaults: defaults)

        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertNil(store.currentAccount)
        XCTAssertFalse(store.didLoadAccountsSuccessfully)
        let backupKey = defaults.dictionaryRepresentation().keys.first {
            $0.hasPrefix(AccountStore.Key.unreadableAccountsPrefix)
        }
        XCTAssertNotNil(backupKey)
        XCTAssertEqual(backupKey.flatMap { defaults.data(forKey: $0) }, unreadable)
        XCTAssertEqual(defaults.data(forKey: AccountStore.Key.accounts), unreadable)
    }

    func testAddAccountCreatesUniqueIdentifierAndPersistsSelection() throws {
        let store = AccountStore(defaults: defaults)
        let first = try XCTUnwrap(store.currentAccount)

        let second = try store.add(displayName: "  デザイン  ", email: "  design@example.com  ")

        XCTAssertNotEqual(second.id, first.id)
        XCTAssertEqual(second.displayName, "デザイン")
        XCTAssertEqual(second.email, "design@example.com")
        XCTAssertEqual(store.accounts.count, 2)
        XCTAssertEqual(store.selectedAccountID, second.id)

        let reloaded = AccountStore(defaults: defaults)
        XCTAssertEqual(reloaded.accounts.count, 2)
        XCTAssertEqual(try XCTUnwrap(reloaded.currentAccount).id, second.id)
    }

    func testAddRejectsSixthAccount() throws {
        let store = AccountStore(defaults: defaults)
        for index in 2...5 {
            try store.add(displayName: "アカウント \(index)", email: nil)
        }
        XCTAssertEqual(store.accounts.count, 5)

        XCTAssertThrowsError(try store.add(displayName: "6 件目", email: nil)) { error in
            XCTAssertEqual(error as? AccountStoreError, .limitReached)
        }
        XCTAssertEqual(store.accounts.count, 5)
    }

    func testUpdateKeepsIdentifierAndPersists() throws {
        let store = AccountStore(defaults: defaults)
        let added = try store.add(displayName: "追加", email: nil)

        try store.update(id: added.id, displayName: "変更後", email: "renamed@example.com")

        let updated = try XCTUnwrap(store.accounts.first { $0.id == added.id })
        XCTAssertEqual(updated.displayName, "変更後")
        XCTAssertEqual(updated.email, "renamed@example.com")
        XCTAssertEqual(updated.createdAt, added.createdAt)

        let reloaded = AccountStore(defaults: defaults)
        let reloadedAccount = try XCTUnwrap(reloaded.accounts.first { $0.id == added.id })
        XCTAssertEqual(reloadedAccount.displayName, "変更後")
        XCTAssertEqual(reloadedAccount.email, "renamed@example.com")
    }

    func testSelectPersistsAndIgnoresUnknownIdentifier() throws {
        let store = AccountStore(defaults: defaults)
        let first = try XCTUnwrap(store.currentAccount)
        let second = try store.add(displayName: "2 件目", email: nil)
        XCTAssertEqual(store.selectedAccountID, second.id)

        store.select(id: first.id)
        XCTAssertEqual(store.selectedAccountID, first.id)

        store.select(id: UUID())
        XCTAssertEqual(store.selectedAccountID, first.id)

        let reloaded = AccountStore(defaults: defaults)
        XCTAssertEqual(reloaded.selectedAccountID, first.id)
    }

    func testEmptyAccountListStaysEmptyAcrossLoads() throws {
        let empty = try JSONEncoder().encode([Account]())
        defaults.set(empty, forKey: AccountStore.Key.accounts)

        let store = AccountStore(defaults: defaults)
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertNil(store.currentAccount)
        XCTAssertNil(store.selectedAccountID)

        let reloaded = AccountStore(defaults: defaults)
        XCTAssertTrue(reloaded.accounts.isEmpty)
        XCTAssertEqual(defaults.data(forKey: AccountStore.Key.accounts), empty)
    }

    func testAccountAtShortcutIndexReturnsFirstFive() throws {
        let store = AccountStore(defaults: defaults)
        for index in 2...5 {
            try store.add(displayName: "アカウント \(index)", email: nil)
        }

        XCTAssertEqual(store.account(at: 0)?.displayName, "アカウント 1")
        XCTAssertEqual(store.account(at: 4)?.displayName, "アカウント 5")
        XCTAssertNil(store.account(at: 5))
        XCTAssertNil(store.account(at: -1))
    }

    func testRemoveSelectedAccountFallsBackToNextAndPersists() throws {
        let store = AccountStore(defaults: defaults)
        let first = try XCTUnwrap(store.currentAccount)
        let second = try store.add(displayName: "2 件目", email: nil)
        let third = try store.add(displayName: "3 件目", email: nil)

        store.select(id: second.id)
        XCTAssertTrue(store.removeFromList(id: second.id))

        XCTAssertEqual(store.accounts.count, 2)
        XCTAssertEqual(store.selectedAccountID, third.id)

        store.select(id: third.id)
        XCTAssertTrue(store.removeFromList(id: third.id))
        XCTAssertEqual(store.selectedAccountID, first.id)

        let reloaded = AccountStore(defaults: defaults)
        XCTAssertEqual(reloaded.accounts.count, 1)
        XCTAssertEqual(reloaded.selectedAccountID, first.id)
    }

    func testRemovingLastAccountStaysEmptyAcrossLoads() throws {
        let store = AccountStore(defaults: defaults)
        let only = try XCTUnwrap(store.currentAccount)

        XCTAssertTrue(store.removeFromList(id: only.id))
        XCTAssertTrue(store.accounts.isEmpty)
        XCTAssertNil(store.selectedAccountID)

        let reloaded = AccountStore(defaults: defaults)
        XCTAssertTrue(reloaded.accounts.isEmpty)
        XCTAssertNil(reloaded.currentAccount)
        XCTAssertTrue(reloaded.didLoadAccountsSuccessfully)
    }

    func testRemovingNonSelectedAccountKeepsSelection() throws {
        let store = AccountStore(defaults: defaults)
        let first = try XCTUnwrap(store.currentAccount)
        let second = try store.add(displayName: "2 件目", email: nil)

        store.select(id: first.id)
        XCTAssertTrue(store.removeFromList(id: second.id))
        XCTAssertEqual(store.selectedAccountID, first.id)
        XCTAssertEqual(store.accounts.count, 1)
    }

    func testMoveAccountReordersAndKeepsSelection() throws {
        let store = AccountStore(defaults: defaults)
        let first = try XCTUnwrap(store.currentAccount)
        let second = try store.add(displayName: "2 件目", email: nil)
        let third = try store.add(displayName: "3 件目", email: nil)
        store.select(id: second.id)

        XCTAssertTrue(store.moveAccount(from: 0, to: 2))
        XCTAssertEqual(store.accounts.map(\.id), [second.id, third.id, first.id])
        XCTAssertEqual(store.selectedAccountID, second.id)

        let reloaded = AccountStore(defaults: defaults)
        XCTAssertEqual(reloaded.accounts.map(\.id), [second.id, third.id, first.id])
        XCTAssertEqual(reloaded.selectedAccountID, second.id)
    }

    func testMoveAccountRejectsInvalidIndexes() throws {
        let store = AccountStore(defaults: defaults)
        _ = try store.add(displayName: "2 件目", email: nil)
        let before = store.accounts.map(\.id)

        XCTAssertFalse(store.moveAccount(from: -1, to: 0))
        XCTAssertFalse(store.moveAccount(from: 0, to: 99))
        XCTAssertFalse(store.moveAccount(from: 0, to: 0))
        XCTAssertEqual(store.accounts.map(\.id), before)
    }

    @MainActor
    func testOrphanIDsExcludeKnownAccounts() {
        let knownA = UUID()
        let orphan = UUID()
        let knownB = UUID()

        let result = AccountOrphanCleaner.orphanIDs(
            all: [knownA, orphan, knownB],
            keeping: [knownA, knownB]
        )

        XCTAssertEqual(result, [orphan])
    }

    func testValidationRejectsInvalidInputs() {
        let store = AccountStore(defaults: defaults)

        XCTAssertThrowsError(try store.add(displayName: "   ", email: nil)) { error in
            XCTAssertEqual(error as? AccountStoreError, .emptyDisplayName)
        }
        XCTAssertThrowsError(try store.add(displayName: String(repeating: "a", count: 65), email: nil)) { error in
            XCTAssertEqual(error as? AccountStoreError, .displayNameTooLong)
        }
        XCTAssertThrowsError(try store.add(displayName: "改行\nあり", email: nil)) { error in
            XCTAssertEqual(error as? AccountStoreError, .displayNameContainsNewline)
        }
        XCTAssertThrowsError(try store.add(displayName: "有効", email: "a@b@c")) { error in
            XCTAssertEqual(error as? AccountStoreError, .invalidEmail)
        }
        XCTAssertEqual(store.accounts.count, 1)
    }
}
