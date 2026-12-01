import Combine
import Foundation
import os
import WebKit

private let navigationLogger = Logger(subsystem: "net.wizard-limit.polyphony", category: "navigation")

enum WebViewMode: Equatable, Sendable {
    case museAccount
    case browser
}

@MainActor
final class WebViewModel: NSObject, ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var failedURL: URL?
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var currentURL: URL?

    let webView: WKWebView
    let mode: WebViewMode
    let dataStore: WKWebsiteDataStore

    private static let museHomeURL = URL(string: "https://muse.ai/")!
    private let initialURL: URL?
    private var onURLChange: ((URL?) -> Void)?
    private var onOpenInBrowserTab: ((URL) -> Void)?
    private var hasLoadedInitialPage = false
    private(set) var isEnterNewlineEnabled = true

    init(
        dataStore: WKWebsiteDataStore,
        initialURL: URL? = nil,
        mode: WebViewMode = .museAccount,
        onURLChange: ((URL?) -> Void)? = nil
    ) {
        self.dataStore = dataStore
        self.mode = mode
        self.initialURL = initialURL
        self.onURLChange = onURLChange

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.isElementFullscreenEnabled = true
        if mode == .museAccount {
            configuration.userContentController.addUserScript(
                WKUserScript(
                    source: MuseTextInputScript.source,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                )
            )
        }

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

        if let initialURL, canRestore(initialURL) {
            load(initialURL)
        } else if mode == .museAccount {
            loadHome()
        }
    }

    func setURLChangeHandler(_ handler: ((URL?) -> Void)?) {
        onURLChange = handler
    }

    func setOpenInBrowserTabHandler(_ handler: ((URL) -> Void)?) {
        onOpenInBrowserTab = handler
    }

    func setEnterNewlineEnabled(_ enabled: Bool) {
        isEnterNewlineEnabled = enabled
        applyEnterNewlineSetting()
    }

    private func applyEnterNewlineSetting() {
        guard mode == .museAccount else { return }
        let value = isEnterNewlineEnabled ? "true" : "false"
        webView.evaluateJavaScript(
            "window.__polyphonySetEnterNewlineEnabled && window.__polyphonySetEnterNewlineEnabled(\(value));",
            completionHandler: nil
        )
    }

    func load(_ url: URL) {
        guard canRestore(url) else { return }
        errorMessage = nil
        failedURL = nil
        updateCurrentURL(url)
        webView.load(URLRequest(url: url))
    }

    func loadHome() {
        errorMessage = nil
        failedURL = nil

        switch mode {
        case .museAccount:
            load(Self.museHomeURL)
        case .browser:
            updateCurrentURL(nil)
            webView.load(URLRequest(url: URL(string: "about:blank")!))
        }
    }

    func reload() {
        errorMessage = nil
        failedURL = nil
        if webView.url == nil {
            if mode == .museAccount {
                loadHome()
            }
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

    private func canRestore(_ url: URL) -> Bool {
        switch mode {
        case .museAccount:
            return URLRestorePolicy.isRestorable(url)
        case .browser:
            return BrowserURLRestorePolicy.isRestorable(url)
        }
    }

    private func updateCurrentURL(_ url: URL?) {
        if url?.scheme?.lowercased() == "about" {
            currentURL = nil
        } else {
            currentURL = url
        }
    }

    private func fail(_ error: Error, url: URL?) {
        let nsError = error as NSError

        // 自前のポリシー判定でキャンセルしたナビゲーション。外部リンクを
        // ブラウザタブで開いただけでエラー画面を出さない。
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
        updateCurrentURL(failedURL)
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

        if mode == .browser {
            decisionHandler(BrowserNavigationPolicy.isAllowed(url) ? .allow : .cancel)
            return
        }

        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        switch URLPolicy.accountIntent(for: url, isMainFrame: isMainFrame) {
        case .allow:
            decisionHandler(.allow)
        case .openInBrowserTab(let targetURL):
            if navigationAction.targetFrame == nil {
                // 新しいウィンドウ要求。実際のタブ作成は createWebViewWith で行う。
                decisionHandler(.allow)
            } else {
                onOpenInBrowserTab?(targetURL)
                decisionHandler(.cancel)
            }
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
        updateCurrentURL(webView.url)
        onURLChange?(webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        refreshNavigationState()
        applyEnterNewlineSetting()
        updateCurrentURL(webView.url)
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

        if mode == .browser {
            if BrowserNavigationPolicy.isAllowed(url) {
                webView.load(navigationAction.request)
            }
            return nil
        }

        switch URLPolicy.accountIntent(for: url, isMainFrame: true) {
        case .allow:
            // about:blank の新しいウィンドウは従来どおり開かない。
            if URLPolicy.isAllowed(url) {
                webView.load(navigationAction.request)
            }
        case .openInBrowserTab(let targetURL):
            onOpenInBrowserTab?(targetURL)
        case .block:
            break
        }
        return nil
    }
}
