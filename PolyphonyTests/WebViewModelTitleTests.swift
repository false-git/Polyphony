#if os(macOS)
import Foundation
import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class WebViewModelTitleTests: XCTestCase {
    private func makeModelWithoutTitleMessages() -> WebViewModel {
        let model = WebViewModel(dataStore: .nonPersistent(), mode: .browser)
        // スクリプトからの polyphonyTitle を外し、KVO だけで pageTitle が
        // 更新されることを確認する。
        model.webView.configuration.userContentController
            .removeScriptMessageHandler(forName: WebViewModel.titleMessageHandlerName)
        return model
    }

    private func loadInitialPage(_ model: WebViewModel) async -> Bool {
        model.webView.loadHTMLString(
            "<html><head><title>Initial</title></head><body></body></html>",
            baseURL: URL(string: "https://example.com/")!
        )
        return await waitUntil { model.pageTitle == "Initial" }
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

    func testKVOUpdatesPageTitleAndTitleChangeHandler() async throws {
        let model = makeModelWithoutTitleMessages()
        var titles: [String?] = []
        model.setTitleChangeHandler { title in
            titles.append(title)
        }

        let loaded = await loadInitialPage(model)
        XCTAssertTrue(loaded)

        try await model.webView.evaluateJavaScript("document.title = 'KVO Updated'")
        let updated = await waitUntil { model.pageTitle == "KVO Updated" }
        XCTAssertTrue(updated)
        XCTAssertEqual(model.pageTitle, "KVO Updated")
        XCTAssertTrue(titles.contains("KVO Updated"))
    }

    func testKVOTitleHandlerIgnoresEmptyNilAndWhitespace() async throws {
        let model = makeModelWithoutTitleMessages()
        var titles: [String?] = []
        model.setTitleChangeHandler { title in
            titles.append(title)
        }

        let loaded = await loadInitialPage(model)
        XCTAssertTrue(loaded)
        let titleCountBeforeEmpty = titles.count

        model.updatePageTitleFromWebViewTitle(nil)
        model.updatePageTitleFromWebViewTitle("")
        model.updatePageTitleFromWebViewTitle("   \n\t")
        XCTAssertEqual(model.pageTitle, "Initial")
        XCTAssertEqual(titles.count, titleCountBeforeEmpty)

        try await model.webView.evaluateJavaScript("document.title = ''")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(model.pageTitle, "Initial")

        try await model.webView.evaluateJavaScript("document.title = 'Restored'")
        let restored = await waitUntil { model.pageTitle == "Restored" }
        XCTAssertTrue(restored)
        XCTAssertEqual(model.pageTitle, "Restored")
        XCTAssertTrue(titles.contains("Restored"))
    }

    func testKVOTitleHandlerKeepsWorkingAcrossSPATitleChangesAndPageshow() async throws {
        let model = makeModelWithoutTitleMessages()
        var titles: [String?] = []
        model.setTitleChangeHandler { title in
            titles.append(title)
        }

        let loaded = await loadInitialPage(model)
        XCTAssertTrue(loaded)

        try await model.webView.evaluateJavaScript("document.title = 'SPA One'")
        let sawFirst = await waitUntil { model.pageTitle == "SPA One" }
        XCTAssertTrue(sawFirst)

        try await model.webView.evaluateJavaScript(
            "document.title = 'SPA Two'; window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true }))"
        )
        let sawSecond = await waitUntil { model.pageTitle == "SPA Two" }
        XCTAssertTrue(sawSecond)
        XCTAssertEqual(model.pageTitle, "SPA Two")
        XCTAssertTrue(titles.contains("SPA One"))
        XCTAssertTrue(titles.contains("SPA Two"))
    }

    func testWebViewTitleHandlerTrimsAndDeduplicates() {
        let model = makeModelWithoutTitleMessages()
        var titles: [String?] = []
        model.setTitleChangeHandler { title in
            titles.append(title)
        }

        model.updatePageTitleFromWebViewTitle("  Trimmed Title  ")
        XCTAssertEqual(model.pageTitle, "Trimmed Title")
        XCTAssertEqual(titles, ["Trimmed Title"])

        model.updatePageTitleFromWebViewTitle("Trimmed Title")
        XCTAssertEqual(model.pageTitle, "Trimmed Title")
        XCTAssertEqual(titles, ["Trimmed Title"])
    }
}
#endif
