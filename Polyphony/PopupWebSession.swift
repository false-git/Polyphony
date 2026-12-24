import Foundation
import os
import WebKit

private let popupLogger = Logger(subsystem: "net.wizard-limit.polyphony", category: "popup")

/// ポップアップを閉じた理由。ログと後始末の分岐に使う。
enum PopupCloseReason: String, Equatable, Sendable {
    case pageClosed
    case user
    case parentClosed
    case accountDeleted
    case mainWindowClosed
    case appTerminating
}

/// ポップアップを表示・破棄するプラットフォーム別のプレゼンタ。
@MainActor
protocol PopupPresenting: AnyObject {
    func present(_ session: PopupWebSession)
    func dismiss(_ session: PopupWebSession)
}

/// ポップアップの親（アカウントタブまたは別のポップアップ）。
@MainActor
protocol PopupHosting: AnyObject {
    var hostWebView: WKWebView { get }
    func attachPopup(_ popup: PopupWebSession)
    func detachPopup(_ popup: PopupWebSession)
    func closeAllPopups(reason: PopupCloseReason)
}

/// WebKit が要求した新しいウィンドウを、アプリ所有の子 WKWebView として表す。
///
/// WebKit が渡す configuration をそのまま使うため、親アカウントの
/// websiteDataStore（Cookie・localStorage）を引き継ぐ。Muse 用の
/// ユーザースクリプトは OAuth ページに注入しないよう、userContentController
/// だけを空のものに差し替える。
@MainActor
final class PopupWebSession: NSObject {
    let id = UUID()
    let depth: Int
    let webView: WKWebView
    let windowFeatures: WKWindowFeatures

    private(set) var isClosed = false
    private(set) var closeReason: PopupCloseReason?
    private(set) var pageTitle: String?
    private(set) var currentHost: String?

    /// ページ title やホストが変わったときに呼ぶ。プレゼンタが窓の表示を更新する。
    var onMetadataChange: (() -> Void)?

    private weak var parent: (any PopupHosting)?
    private let presenter: any PopupPresenting
    private var childPopups: [UUID: PopupWebSession] = [:]
    private var titleObservation: NSKeyValueObservation?

    init(
        configuration: WKWebViewConfiguration,
        parent: any PopupHosting,
        depth: Int,
        presenter: any PopupPresenting,
        windowFeatures: WKWindowFeatures
    ) {
        self.parent = parent
        self.depth = depth
        self.presenter = presenter
        self.windowFeatures = windowFeatures

        // 親のユーザースクリプト（Enter 改行、title 監視、動画 poster、
        // Markdown コピー、HTML プレビュー）を OAuth ページに注入しない。
        configuration.userContentController = WKUserContentController()

        self.webView = WKWebView(frame: .zero, configuration: configuration)

        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true

        // SPA の OAuth 画面はナビゲーション完了後に title を変えることがある。
        titleObservation = webView.observe(\.title, options: [.new]) { [weak self, weak webView] _, _ in
            Task { @MainActor [weak self, weak webView] in
                guard let self, let webView else { return }
                self.updateMetadata(title: webView.title, url: webView.url)
            }
        }
    }

    /// 子ポップアップを作る。作成できたら webView を返す。
    /// `createWebViewWith` から呼ぶほか、単体テストからも呼べる。
    func makeChildPopupIfNeeded(
        url: URL?,
        navigationType: WKNavigationType,
        configuration: WKWebViewConfiguration,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard PopupNavigationPolicy.shouldOpenPopup(
            url: url,
            navigationType: navigationType,
            hasPresenter: true,
            mode: .museAccount,
            allowsAnyHTTPSNavigation: true
        ) else {
            return nil
        }

        let nextDepth = depth + 1
        guard PopupNavigationPolicy.canCreatePopup(atDepth: nextDepth) else {
            popupLogger.info(
                "popup_depth_exceeded depth=\(nextDepth) host=\(url?.host ?? "-", privacy: .public)"
            )
            return nil
        }

        let child = PopupWebSession(
            configuration: configuration,
            parent: self,
            depth: nextDepth,
            presenter: presenter,
            windowFeatures: windowFeatures
        )
        childPopups[child.id] = child
        popupLogger.info(
            "open depth=\(nextDepth) host=\(url?.host ?? "-", privacy: .public)"
        )
        presenter.present(child)
        return child.webView
    }

    /// ページ側の `window.close()`、ユーザー操作、親の終了などから呼ぶ。
    /// 冪等。子孫ポップアップを先に閉じる。
    func close(reason: PopupCloseReason) {
        guard !isClosed else { return }
        isClosed = true
        closeReason = reason
        popupLogger.info(
            "close reason=\(reason.rawValue, privacy: .public) depth=\(self.depth) host=\(self.currentHost ?? "-", privacy: .public)"
        )

        let children = Array(childPopups.values)
        for child in children {
            child.close(reason: reason == .pageClosed ? .parentClosed : reason)
        }
        childPopups.removeAll()

        if reason == .user {
            // アプリ起点の閉じる操作でも、ページ側の WindowProxy を
            // 閉じられるようにする。評価できなくても後始末は続ける。
            webView.evaluateJavaScript("window.close()", completionHandler: nil)
        }

        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        titleObservation?.invalidate()
        titleObservation = nil
        webView.removeFromSuperview()

        onMetadataChange = nil
        presenter.dismiss(self)
        parent?.detachPopup(self)
        parent = nil
    }

    /// ナビゲーション完了時などに title とホストを更新する。
    /// 単体テストからも呼べるよう internal にしている。
    func updateMetadata(title: String?, url: URL?) {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let newTitle = (trimmed?.isEmpty == false) ? trimmed : nil

        let scheme = url?.scheme?.lowercased()
        let rawHost = (scheme == "http" || scheme == "https") ? url?.host : nil
        let newHost = (rawHost?.isEmpty == false) ? rawHost : nil

        guard newTitle != pageTitle || newHost != currentHost else { return }
        pageTitle = newTitle
        currentHost = newHost
        onMetadataChange?()
    }

    /// 窓やナビゲーションバーに出す title。title が空ならホスト、それも
    /// なければ「接続」。
    var displayTitle: String {
        pageTitle ?? currentHost ?? "接続"
    }

    /// 窓のサブタイトルやナビゲーションバーの prompt に出すホスト。
    var hostDisplay: String? {
        currentHost
    }

    /// 配置の基準となる親の WebView。自分自身の webView ではなく、
    /// アカウントタブ（`WebViewModel.webView`）または親ポップアップの
    /// webView を返す。
    var parentHostWebView: WKWebView? {
        parent?.hostWebView
    }

    var popupCount: Int {
        childPopups.count
    }

    private func refreshMetadata() {
        updateMetadata(title: webView.title, url: webView.url)
    }
}

extension PopupWebSession: PopupHosting {
    var hostWebView: WKWebView {
        webView
    }

    func attachPopup(_ popup: PopupWebSession) {
        childPopups[popup.id] = popup
    }

    func detachPopup(_ popup: PopupWebSession) {
        childPopups.removeValue(forKey: popup.id)
    }

    func closeAllPopups(reason: PopupCloseReason) {
        let children = Array(childPopups.values)
        for child in children {
            child.close(reason: reason)
        }
    }
}

extension PopupWebSession: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }

        if navigationAction.shouldPerformDownload {
            popupLogger.info(
                "download_blocked scheme=\(url.scheme ?? "-", privacy: .public) host=\(url.host ?? "-", privacy: .public)"
            )
            decisionHandler(.cancel)
            return
        }

        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        switch PopupNavigationPolicy.decision(for: url, isMainFrame: isMainFrame) {
        case .allow:
            decisionHandler(.allow)
        case .block:
            popupLogger.info(
                "blocked scheme=\(url.scheme ?? "-", privacy: .public) host=\(url.host ?? "-", privacy: .public) frame=\(isMainFrame ? "main" : "sub", privacy: .public)"
            )
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        popupLogger.debug("start host=\(webView.url?.host ?? "-", privacy: .public) depth=\(self.depth)")
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        refreshMetadata()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshMetadata()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        popupLogger.error(
            "fail depth=\(self.depth) host=\(self.currentHost ?? "-", privacy: .public) code=\((error as NSError).code)"
        )
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        popupLogger.error(
            "provisional_fail depth=\(self.depth) host=\(self.currentHost ?? "-", privacy: .public) code=\((error as NSError).code)"
        )
    }
}

extension PopupWebSession: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        let kind = MediaCaptureKind(type)
        let outcome = MediaCapturePolicy.evaluate(
            surface: .popup,
            originProtocol: origin.protocol,
            originHost: origin.host,
            kind: kind
        )
        MediaCapturePolicy.log(
            surface: .popup,
            originHost: origin.host,
            kind: kind,
            outcome: outcome
        )
        decisionHandler(outcome.permissionDecision)
    }

    #if os(macOS)
    func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor ([URL]?) -> Void
    ) {
        FileOpenPanelCoordinator.shared.present(
            request: FileOpenPanelRequest(parameters: parameters),
            from: webView,
            surface: .popup,
            completion: completionHandler
        )
    }
    #endif

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        makeChildPopupIfNeeded(
            url: navigationAction.request.url,
            navigationType: navigationAction.navigationType,
            configuration: configuration,
            windowFeatures: windowFeatures
        )
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        close(reason: .pageClosed)
    }
}
