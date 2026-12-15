#if os(macOS)
import Foundation
import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class WebViewModelNavigationFailureTests: XCTestCase {
    private func makeModel() -> WebViewModel {
        WebViewModel(dataStore: .nonPersistent(), mode: .browser)
    }

    private var cancellationError: NSError {
        NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
    }

    private var offlineError: NSError {
        NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
    }

    func testCommittedCancellationDoesNotShowError() {
        let model = makeModel()
        model.webView(model.webView, didStartProvisionalNavigation: nil)

        model.webView(model.webView, didFail: nil, withError: cancellationError)

        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.failedURL)
        // 新しい読み込みが無いため、インジケータは止まる。
        XCTAssertFalse(model.isLoading)
    }

    func testProvisionalCancellationDoesNotShowError() {
        let model = makeModel()
        model.webView(model.webView, didStartProvisionalNavigation: nil)

        model.webView(
            model.webView,
            didFailProvisionalNavigation: nil,
            withError: cancellationError
        )

        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.failedURL)
    }

    func testOfflineFailureStillShowsError() {
        let model = makeModel()

        model.webView(model.webView, didFail: nil, withError: offlineError)

        XCTAssertEqual(model.errorMessage, offlineError.localizedDescription)
        XCTAssertFalse(model.errorMessage?.isEmpty ?? true)
    }

    func testPolicyCancellationDoesNotShowError() {
        let model = makeModel()

        model.webView(
            model.webView,
            didFail: nil,
            withError: NSError(domain: "WebKitErrorDomain", code: 102)
        )

        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.failedURL)
    }

    func testRealFailureAfterCancellationStillShowsError() {
        let model = makeModel()
        model.webView(model.webView, didStartProvisionalNavigation: nil)
        model.webView(model.webView, didFail: nil, withError: cancellationError)
        XCTAssertNil(model.errorMessage)

        model.webView(model.webView, didStartProvisionalNavigation: nil)
        model.webView(model.webView, didFail: nil, withError: offlineError)

        XCTAssertEqual(model.errorMessage, offlineError.localizedDescription)
    }
}
#endif
