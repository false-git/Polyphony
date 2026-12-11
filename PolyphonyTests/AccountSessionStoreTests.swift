import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class AccountSessionStoreTests: XCTestCase {
    private var createdAccountIDs: [UUID] = []

    override func tearDown() async throws {
        for id in createdAccountIDs {
            try? await WKWebsiteDataStore.remove(forIdentifier: id)
        }
        createdAccountIDs.removeAll()
        try await super.tearDown()
    }

    func testPopupPresenterIsPropagatedToNewSessions() {
        withDefaults { defaults in
            let store = AccountSessionStore(lastURLStore: LastURLStore(defaults: defaults))
            let presenter = TestPopupPresenter()
            store.setPopupPresenter(presenter)

            let id = makeAccountID()
            let session = store.session(for: id)
            let webView = session.model.makePopupIfNeeded(
                url: URL(string: "about:blank")!,
                navigationType: .other,
                configuration: makeConfiguration(for: session.model),
                windowFeatures: WKWindowFeatures()
            )

            XCTAssertNotNil(webView)
            XCTAssertEqual(presenter.presented.count, 1)
        }
    }

    func testPopupPresenterIsPropagatedToExistingSessions() {
        withDefaults { defaults in
            let store = AccountSessionStore(lastURLStore: LastURLStore(defaults: defaults))
            let id = makeAccountID()
            let session = store.session(for: id)

            let presenter = TestPopupPresenter()
            store.setPopupPresenter(presenter)

            let webView = session.model.makePopupIfNeeded(
                url: URL(string: "about:blank")!,
                navigationType: .other,
                configuration: makeConfiguration(for: session.model),
                windowFeatures: WKWindowFeatures()
            )

            XCTAssertNotNil(webView)
            XCTAssertEqual(presenter.presented.count, 1)
        }
    }

    func testRemoveSessionClosesItsPopups() {
        withDefaults { defaults in
            let store = AccountSessionStore(lastURLStore: LastURLStore(defaults: defaults))
            let presenter = TestPopupPresenter()
            store.setPopupPresenter(presenter)

            let id = makeAccountID()
            let session = store.session(for: id)
            let webView = session.model.makePopupIfNeeded(
                url: URL(string: "about:blank")!,
                navigationType: .other,
                configuration: makeConfiguration(for: session.model),
                windowFeatures: WKWindowFeatures()
            )
            XCTAssertNotNil(webView)
            XCTAssertEqual(session.model.popupCount, 1)

            let removed = store.removeSession(for: id)

            XCTAssertNotNil(removed)
            XCTAssertEqual(store.retainedSessionCount, 0)
            XCTAssertEqual(session.model.popupCount, 0)
            XCTAssertEqual(presenter.dismissed.count, 1)
        }
    }

    func testCloseAllPopupsClosesEveryAccountPopup() {
        withDefaults { defaults in
            let store = AccountSessionStore(lastURLStore: LastURLStore(defaults: defaults))
            let presenter = TestPopupPresenter()
            store.setPopupPresenter(presenter)

            let first = store.session(for: makeAccountID())
            let second = store.session(for: makeAccountID())
            for session in [first, second] {
                _ = session.model.makePopupIfNeeded(
                    url: URL(string: "about:blank")!,
                    navigationType: .other,
                    configuration: makeConfiguration(for: session.model),
                    windowFeatures: WKWindowFeatures()
                )
            }

            store.closeAllPopups(reason: .mainWindowClosed)

            XCTAssertEqual(first.model.popupCount, 0)
            XCTAssertEqual(second.model.popupCount, 0)
            XCTAssertEqual(presenter.dismissed.count, 2)
        }
    }

    private func makeAccountID() -> UUID {
        let id = UUID()
        createdAccountIDs.append(id)
        return id
    }

    private func makeConfiguration(for model: WebViewModel) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = model.dataStore
        return configuration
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
