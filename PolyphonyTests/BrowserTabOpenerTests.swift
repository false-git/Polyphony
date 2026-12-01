import XCTest
@testable import Polyphony

@MainActor
final class BrowserTabOpenerTests: XCTestCase {
    func testOpenCreatesSelectsAndSavesInitialURL() {
        withDefaults { defaults in
            let browserTabs = BrowserTabStore(defaults: defaults)
            let lastURLStore = BrowserLastURLStore(defaults: defaults)
            let browserSessionStore = BrowserSessionStore(lastURLStore: lastURLStore)
            let tabSelection = TabSelectionStore(defaults: defaults)
            let opener = BrowserTabOpener(
                browserTabs: browserTabs,
                browserSessionStore: browserSessionStore,
                tabSelection: tabSelection
            )

            let url = URL(string: "https://example.com/article?q=1")!
            guard let tab = opener.open(url) else {
                return XCTFail("browser tab should be created")
            }

            XCTAssertEqual(browserTabs.tabs.map(\.id), [tab.id])
            XCTAssertEqual(browserTabs.selectedTabID, tab.id)
            XCTAssertEqual(tabSelection.active, .browser(tab.id))
            XCTAssertEqual(lastURLStore.lastURL(for: tab.id), url)
        }
    }

    func testOpenAddsTabsWithoutReplacingExistingOnes() {
        withDefaults { defaults in
            let browserTabs = BrowserTabStore(defaults: defaults)
            let lastURLStore = BrowserLastURLStore(defaults: defaults)
            let browserSessionStore = BrowserSessionStore(lastURLStore: lastURLStore)
            let tabSelection = TabSelectionStore(defaults: defaults)
            let opener = BrowserTabOpener(
                browserTabs: browserTabs,
                browserSessionStore: browserSessionStore,
                tabSelection: tabSelection
            )

            let firstURL = URL(string: "https://example.com/one")!
            let secondURL = URL(string: "http://example.com/two")!
            guard let first = opener.open(firstURL),
                  let second = opener.open(secondURL) else {
                return XCTFail("browser tabs should be created")
            }

            XCTAssertEqual(browserTabs.tabs.count, 2)
            XCTAssertEqual(browserTabs.tabs.map(\.id), [first.id, second.id])
            XCTAssertEqual(browserTabs.selectedTabID, second.id)
            XCTAssertEqual(tabSelection.active, .browser(second.id))
            XCTAssertEqual(lastURLStore.lastURL(for: first.id), firstURL)
            XCTAssertEqual(lastURLStore.lastURL(for: second.id), secondURL)
        }
    }

    func testOpenRejectsNonWebURLs() {
        withDefaults { defaults in
            let browserTabs = BrowserTabStore(defaults: defaults)
            let lastURLStore = BrowserLastURLStore(defaults: defaults)
            let browserSessionStore = BrowserSessionStore(lastURLStore: lastURLStore)
            let tabSelection = TabSelectionStore(defaults: defaults)
            let opener = BrowserTabOpener(
                browserTabs: browserTabs,
                browserSessionStore: browserSessionStore,
                tabSelection: tabSelection
            )

            XCTAssertNil(opener.open(URL(string: "javascript:alert(1)")!))
            XCTAssertNil(opener.open(URL(string: "file:///tmp/example.html")!))
            XCTAssertNil(opener.open(URL(string: "about:blank")!))
            XCTAssertTrue(browserTabs.tabs.isEmpty)
            XCTAssertNil(tabSelection.active)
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
