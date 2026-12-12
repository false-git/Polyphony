import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class FileOpenPanelCoordinatorTests: XCTestCase {
    func testFirstRequestPresentsAndReturnsSelectedURLs() {
        let presenter = TestFileOpenPanelPresenter()
        let coordinator = FileOpenPanelCoordinator(presenter: presenter)
        let webView = WKWebView()
        let url = URL(fileURLWithPath: "/tmp/example.txt")
        var completions: [[URL]?] = []

        coordinator.present(
            request: FileOpenPanelRequest(allowsMultipleSelection: true),
            from: webView,
            surface: .account
        ) {
            completions.append($0)
        }

        XCTAssertEqual(presenter.callCount, 1)
        XCTAssertEqual(
            presenter.lastRequest,
            FileOpenPanelRequest(allowsMultipleSelection: true)
        )

        presenter.complete(.selected([url]))

        XCTAssertEqual(completions.count, 1)
        XCTAssertEqual(completions[0] ?? [], [url])
    }

    func testSecondRequestWhilePresentingIsCancelledWithoutPresenting() {
        let presenter = TestFileOpenPanelPresenter()
        let coordinator = FileOpenPanelCoordinator(presenter: presenter)
        let webView = WKWebView()
        var firstCompletions: [[URL]?] = []
        var secondCompletions: [[URL]?] = []

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .account
        ) {
            firstCompletions.append($0)
        }
        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .browser
        ) {
            secondCompletions.append($0)
        }

        XCTAssertEqual(presenter.callCount, 1)
        XCTAssertEqual(secondCompletions.count, 1)
        XCTAssertNil(secondCompletions[0])

        presenter.complete(.selected([URL(fileURLWithPath: "/tmp/first.txt")]))

        XCTAssertEqual(firstCompletions.count, 1)
        XCTAssertEqual(secondCompletions.count, 1)
    }

    func testCompletionIsCalledOnlyOnceAndBusyIsReleased() {
        let presenter = TestFileOpenPanelPresenter()
        let coordinator = FileOpenPanelCoordinator(presenter: presenter)
        let webView = WKWebView()
        let first = URL(fileURLWithPath: "/tmp/first.txt")
        let second = URL(fileURLWithPath: "/tmp/second.txt")
        var completions: [[URL]?] = []

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .account
        ) {
            completions.append($0)
        }

        presenter.complete(.selected([first]))
        presenter.complete(.selected([second]))

        XCTAssertEqual(completions.count, 1)
        XCTAssertEqual(completions[0] ?? [], [first])

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .account
        ) {
            completions.append($0)
        }

        XCTAssertEqual(presenter.callCount, 2)
    }

    func testFailureCompletesWithNilAndReleasesBusy() {
        let presenter = TestFileOpenPanelPresenter()
        let coordinator = FileOpenPanelCoordinator(presenter: presenter)
        let webView = WKWebView()
        var completions: [[URL]?] = []

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .account
        ) {
            completions.append($0)
        }

        presenter.complete(.failed(.noWindow))

        XCTAssertEqual(completions.count, 1)
        XCTAssertNil(completions[0])

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .account
        ) {
            completions.append($0)
        }

        XCTAssertEqual(presenter.callCount, 2)
    }

    func testCancelCompletesWithNilAndReleasesBusy() {
        let presenter = TestFileOpenPanelPresenter()
        let coordinator = FileOpenPanelCoordinator(presenter: presenter)
        let webView = WKWebView()
        var completions: [[URL]?] = []

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .account
        ) {
            completions.append($0)
        }

        presenter.complete(.cancelled)

        XCTAssertEqual(completions.count, 1)
        XCTAssertNil(completions[0])

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .account
        ) {
            completions.append($0)
        }

        XCTAssertEqual(presenter.callCount, 2)
    }

    func testMissingPresenterCompletesWithNil() {
        let coordinator = FileOpenPanelCoordinator(presenter: nil)
        let webView = WKWebView()
        var completions: [[URL]?] = []

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .popup
        ) {
            completions.append($0)
        }

        XCTAssertEqual(completions.count, 1)
        XCTAssertNil(completions[0])
    }

    func testBusyIsReleasedBeforeExternalCompletionRuns() {
        let presenter = TestFileOpenPanelPresenter()
        let coordinator = FileOpenPanelCoordinator(presenter: presenter)
        let webView = WKWebView()
        let first = URL(fileURLWithPath: "/tmp/first.txt")

        coordinator.present(
            request: FileOpenPanelRequest(),
            from: webView,
            surface: .account
        ) { _ in
            coordinator.present(
                request: FileOpenPanelRequest(),
                from: webView,
                surface: .account
            ) { _ in }
        }

        presenter.complete(.selected([first]))

        XCTAssertEqual(presenter.callCount, 2)
    }
}

@MainActor
private final class TestFileOpenPanelPresenter: FileOpenPanelPresenting {
    private(set) var callCount = 0
    private(set) var lastRequest: FileOpenPanelRequest?
    private var completion: (@MainActor (FileOpenPanelResult) -> Void)?

    func present(
        _ request: FileOpenPanelRequest,
        from webView: WKWebView,
        completion: @escaping @MainActor (FileOpenPanelResult) -> Void
    ) {
        callCount += 1
        lastRequest = request
        self.completion = completion
    }

    func complete(_ result: FileOpenPanelResult) {
        completion?(result)
    }
}
