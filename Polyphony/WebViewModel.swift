import AppKit
import Combine
import Foundation
import os
import WebKit

private let navigationLogger = Logger(subsystem: "net.wizard-limit.polyphony", category: "navigation")

@MainActor
final class WebViewModel: NSObject, ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var failedURL: URL?
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false

    let webView: WKWebView

    private static let homeURL = URL(string: "https://muse.ai/")!
    private let initialURL: URL?
    private var onURLChange: ((URL?) -> Void)?
    private var hasLoadedInitialPage = false
    private(set) var isEnterNewlineEnabled = true

    var currentURL: URL? {
        webView.url
    }

    init(
        dataStore: WKWebsiteDataStore,
        initialURL: URL? = nil,
        onURLChange: ((URL?) -> Void)? = nil
    ) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: MuseTextInputScript.source,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        self.initialURL = initialURL
        self.onURLChange = onURLChange

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true

        self.webView = webView
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    func loadInitialPageIfNeeded() {
        guard !hasLoadedInitialPage else { return }
        hasLoadedInitialPage = true

        if let initialURL, URLRestorePolicy.isRestorable(initialURL) {
            webView.load(URLRequest(url: initialURL))
        } else {
            loadHome()
        }
    }

    func setURLChangeHandler(_ handler: ((URL?) -> Void)?) {
        onURLChange = handler
    }

    func setEnterNewlineEnabled(_ enabled: Bool) {
        isEnterNewlineEnabled = enabled
        applyEnterNewlineSetting()
    }

    private func applyEnterNewlineSetting() {
        let value = isEnterNewlineEnabled ? "true" : "false"
        webView.evaluateJavaScript(
            "window.__polyphonySetEnterNewlineEnabled && window.__polyphonySetEnterNewlineEnabled(\(value));",
            completionHandler: nil
        )
    }

    func loadHome() {
        errorMessage = nil
        failedURL = nil
        webView.load(URLRequest(url: Self.homeURL))
    }

    func reload() {
        errorMessage = nil
        failedURL = nil
        if webView.url == nil {
            loadHome()
        } else {
            webView.reload()
        }
    }

    func retry() {
        errorMessage = nil
        if let url = failedURL {
            webView.load(URLRequest(url: url))
        } else {
            reload()
        }
    }

    func goBack() {
        webView.goBack()
    }

    func goForward() {
        webView.goForward()
    }

    private func refreshNavigationState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    private func fail(_ error: Error, url: URL?) {
        let nsError = error as NSError

        // 自前のポリシー判定でキャンセルしたナビゲーション。外部リンクを
        // ブラウザで開いただけでエラー画面を出さない。
        if nsError.domain == "WebKitErrorDomain", nsError.code == 102 {
            navigationLogger.debug("ignored policy cancellation host=\(url?.host ?? "-", privacy: .public)")
            isLoading = false
            refreshNavigationState()
            return
        }

        let failingURL = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        let failingHost = failingURL?.host ?? "-"
        navigationLogger.error(
            "fail domain=\(nsError.domain, privacy: .public) code=\(nsError.code) host=\(failingHost, privacy: .public) current=\(url?.host ?? "-", privacy: .public)"
        )

        isLoading = false
        failedURL = url ?? webView.url
        errorMessage = error.localizedDescription
        refreshNavigationState()
    }
}

extension WebViewModel: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        let frameKind = navigationAction.targetFrame.map { $0.isMainFrame ? "main" : "sub" } ?? "new"
        navigationLogger.debug(
            "decide scheme=\(url.scheme ?? "-", privacy: .public) host=\(url.host ?? "-", privacy: .public) frame=\(frameKind, privacy: .public) type=\(navigationAction.navigationType.rawValue)"
        )

        guard let targetFrame = navigationAction.targetFrame else {
            // 新しいウィンドウ。ここでは安全な URL だけ通し、実際の扱いは
            // WKUIDelegate の createWebViewWith で決める。
            decisionHandler(URLPolicy.canOpenExternally(url) ? .allow : .cancel)
            return
        }

        switch URLPolicy.disposition(for: url, isMainFrame: targetFrame.isMainFrame) {
        case .allow:
            decisionHandler(.allow)
        case .openExternally:
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        case .block:
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        navigationLogger.debug("start host=\(webView.url?.host ?? "-", privacy: .public)")
        isLoading = true
        errorMessage = nil
        failedURL = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        refreshNavigationState()
        applyEnterNewlineSetting()
        onURLChange?(webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        refreshNavigationState()
        applyEnterNewlineSetting()
        onURLChange?(webView.url)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error, url: webView.url)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        fail(error, url: webView.url)
    }
}

extension WebViewModel: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }

        navigationLogger.debug(
            "newWindow scheme=\(url.scheme ?? "-", privacy: .public) host=\(url.host ?? "-", privacy: .public) type=\(navigationAction.navigationType.rawValue)"
        )

        if URLPolicy.isAllowed(url) {
            webView.load(navigationAction.request)
        } else if URLPolicy.canOpenExternally(url) {
            NSWorkspace.shared.open(url)
        }
        return nil
    }
}
