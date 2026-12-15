import Combine
import Foundation
import os
import WebKit

private let navigationLogger = Logger(subsystem: "net.wizard-limit.polyphony", category: "navigation")
private let downloadLogger = Logger(subsystem: "net.wizard-limit.polyphony", category: "download")
private let popupLogger = Logger(subsystem: "net.wizard-limit.polyphony", category: "popup")

/// WKUserContentController はメッセージハンドラを強参照するため、
/// WebViewModel への循環参照を避けるための弱参照プロキシ。
@MainActor
private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WebViewModel?

    init(target: WebViewModel) {
        self.target = target
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

enum WebViewMode: Equatable, Sendable {
    case museAccount
    case browser
}

/// 失敗を通知したデリゲートの種類。ログの切り分けに使う。
private enum NavigationFailureCallback: String {
    case committed
    case provisional
}

@MainActor
final class WebViewModel: NSObject, ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var failedURL: URL?
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var currentURL: URL?
    @Published private(set) var pageTitle: String?

    let webView: WKWebView
    let mode: WebViewMode
    let dataStore: WKWebsiteDataStore

    static let titleMessageHandlerName = "polyphonyTitle"
    // M10-1 診断用（M10-2 で削除する）。
    private static let titleDiagnosticMessageHandlerName = "polyphonyTitleDiag"

    private static let museHomeURL = URL(string: "https://muse.ai/")!
    private let initialURL: URL?
    private var onURLChange: ((URL?) -> Void)?
    private var onOpenInBrowserTab: ((URL) -> Void)?
    private var onTitleChange: ((String?) -> Void)?
    private var popupPresenter: (any PopupPresenting)?
    private var popups: [UUID: PopupWebSession] = [:]
    private var hasLoadedInitialPage = false
    private(set) var isEnterNewlineEnabled = true
    // M10-1 診断用（M10-2 で削除する）。
    private var titleDiagObservation: NSKeyValueObservation?
    private var titleDiagLastWebTitle: String?
    private var titleDiagHasWebTitleSample = false

    #if os(macOS)
    private let downloadsDirectory: URL
    private var reservedDownloadPaths: Set<String> = []
    #endif
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    /// 保存完了・失敗を MainActor 上で通知する。
    /// iOS では共有シートの提示に保存先の一時ファイル URL を使う。
    var onDownloadCompleted: ((Result<URL, Error>) -> Void)?

    init(
        dataStore: WKWebsiteDataStore,
        initialURL: URL? = nil,
        mode: WebViewMode = .museAccount,
        downloadsDirectory: URL? = nil,
        onURLChange: ((URL?) -> Void)? = nil
    ) {
        self.dataStore = dataStore
        self.mode = mode
        self.initialURL = initialURL
        self.onURLChange = onURLChange

        #if os(macOS)
        self.downloadsDirectory = downloadsDirectory ?? DownloadDestination.defaultDirectory()
        #endif

        let controller = WKUserContentController()
        controller.addUserScript(
            WKUserScript(
                source: mode == .museAccount ? MuseTextInputScript.source : MuseTextInputScript.browserSource,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        controller.addUserScript(
            WKUserScript(
                source: Self.titleObserverScript,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        if mode == .museAccount {
            controller.addUserScript(
                WKUserScript(
                    source: MuseVideoPosterStyle.source,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                )
            )
            #if os(macOS)
            controller.addUserScript(
                WKUserScript(
                    source: MuseCopyMarkdownScript.source,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                )
            )
            #endif
            controller.addUserScript(
                WKUserScript(
                    source: Self.htmlPreviewScrollNudgeScript,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                )
            )
            // Muse のタイムラインは仮想リストで行を入れ替える。WebKit の
            // scroll anchoring が行の高さ変化に反応して位置を補正し、上へ
            // 戻されるように見えるため、対象コンテナだけ anchoring を止める。
            #if os(macOS)
            controller.addUserScript(
                WKUserScript(
                    source: MuseScrollAnchorStyle.source,
                    injectionTime: .atDocumentEnd,
                    forMainFrameOnly: true
                )
            )
            #endif
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.userContentController = controller

        // Muse のエージェント表示対策。iOS ではエージェントの動画が全画面
        // プレイヤーに切り替わらないよう、インライン再生を許可する。
        // macOS の設定は変更しない。
        #if os(iOS)
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // Safari 相当のピンチズームを許可する。既定の false ではページの
        // user-scalable / maximum-scale が優先され、Muse の maximum-scale=2
        // を超えて拡大できない。true にすると WebKit が 1.0〜5.0 倍を許容する。
        configuration.ignoresViewportScaleLimits = IOSWebViewZoomPolicy.ignoresViewportScaleLimits
        #endif

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        #if os(macOS)
        webView.allowsMagnification = true
        #elseif os(iOS)
        webView.scrollView.bouncesZoom = IOSWebViewZoomPolicy.bouncesZoom
        #endif

        self.webView = webView
        super.init()

        controller.add(
            WeakScriptMessageHandler(target: self),
            name: Self.titleMessageHandlerName
        )
        controller.add(
            WeakScriptMessageHandler(target: self),
            name: Self.titleDiagnosticMessageHandlerName
        )
        webView.navigationDelegate = self
        webView.uiDelegate = self

        // M10-1 診断用（M10-2 で削除する）。KVO の発火有無だけを記録し、
        // pageTitle は更新しない。
        titleDiagObservation = webView.observe(\.title, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.logTitleDiagnostic("kvoTitle")
            }
        }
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

    func setPopupPresenter(_ presenter: (any PopupPresenting)?) {
        popupPresenter = presenter
    }

    /// アカウントタブでポップアップ対象の新しいウィンドウ要求なら子セッションを
    /// 生成し、WebKit に返す webView を返す。対象外なら nil。
    func makePopupIfNeeded(
        url: URL?,
        navigationType: WKNavigationType,
        configuration: WKWebViewConfiguration,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard mode == .museAccount else { return nil }
        guard PopupNavigationPolicy.isPopupCandidate(
            url: url,
            navigationType: navigationType
        ) else {
            return nil
        }
        guard let popupPresenter else {
            popupLogger.info(
                "popup_presenter_missing host=\(url?.host ?? "-", privacy: .public)"
            )
            return nil
        }

        let session = PopupWebSession(
            configuration: configuration,
            parent: self,
            depth: 1,
            presenter: popupPresenter,
            windowFeatures: windowFeatures
        )
        popups[session.id] = session
        popupLogger.info(
            "popup_open depth=1 host=\(url?.host ?? "-", privacy: .public)"
        )
        popupPresenter.present(session)
        return session.webView
    }

    var popupCount: Int {
        popups.count
    }

    func closeAllPopups(reason: PopupCloseReason) {
        let sessions = Array(popups.values)
        for session in sessions {
            session.close(reason: reason)
        }
    }

    func setTitleChangeHandler(_ handler: ((String?) -> Void)?) {
        onTitleChange = handler
        if let pageTitle {
            handler?(pageTitle)
        }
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

    private func updatePageTitle(_ raw: String?, source: String) {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (trimmed?.isEmpty == false) ? trimmed : nil
        let changed = pageTitle != title
        // M10-1 診断用（M10-2 で削除する）。
        logTitleDiagnostic(
            "pageTitleSet",
            extra: "source=\(source) changed=\(changed) newTitlePresent=\(title != nil) newTitleLen=\(title?.count ?? 0)"
        )
        guard changed else { return }
        pageTitle = title
        onTitleChange?(title)
    }

    /// ナビゲーション完了時のフォールバック。WKWebView.title がまだ nil の間に
    /// タイトル監視スクリプトが先に title を通知しても、その値を消さない。
    private func updatePageTitleFromNavigation() {
        guard let raw = webView.title else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updatePageTitle(trimmed, source: "navigation")
    }

    /// M10-1 診断用（M10-2 で削除する）。
    /// タイトル本文・URL のパスやクエリは記録せず、ホスト名と長さ・変化有無だけを残す。
    private func logTitleDiagnostic(_ event: String, extra: String = "") {
        let raw = webView.title
        let titleChanged: Bool
        if titleDiagHasWebTitleSample {
            titleChanged = titleDiagLastWebTitle != raw
        } else {
            titleChanged = true
        }
        titleDiagLastWebTitle = raw
        titleDiagHasWebTitleSample = true

        let trimmedWebTitle = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedWebTitle = (trimmedWebTitle?.isEmpty == false) ? trimmedWebTitle : nil
        let sameAsPageTitle = normalizedWebTitle == pageTitle

        var fields = "titleDiag event=\(event) host=\(webView.url?.host ?? "-")"
        if !extra.isEmpty {
            fields += " \(extra)"
        }
        fields += " titlePresent=\(raw != nil) titleLen=\(raw?.count ?? 0) titleChanged=\(titleChanged) pageTitlePresent=\(pageTitle != nil) pageTitleLen=\(pageTitle?.count ?? 0) sameAsPageTitle=\(sameAsPageTitle)"
        navigationLogger.debug("\(fields, privacy: .public)")
    }

    private static let titleObserverScript = """
    (() => {
      if (window.__polyphonyTitleObserverInstalled) return;
      window.__polyphonyTitleObserverInstalled = true;
      const notify = () => {
        try {
          window.webkit.messageHandlers.polyphonyTitle.postMessage(document.title || '');
        } catch (e) {}
      };
      // M10-1 診断用（M10-2 で削除する）。
      const notifyDiagnostic = (payload) => {
        try {
          window.webkit.messageHandlers.polyphonyTitleDiag.postMessage(payload);
        } catch (e) {}
      };
      window.addEventListener('pageshow', (event) => {
        notifyDiagnostic(event.persisted ? 'pageshow:1' : 'pageshow:0');
      });
      window.addEventListener('popstate', () => {
        notifyDiagnostic('popstate');
      });
      const start = () => {
        notify();
        const target = document.head || document.documentElement;
        if (!target) return;
        new MutationObserver(notify).observe(target, {
          childList: true,
          subtree: true,
          characterData: true
        });
      };
      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', start, { once: true });
      } else {
        start();
      }
    })();
    """

    /// Muse の htmlpreview プレビュー iframe は、読み込み後に
    /// `html`/`body` の overflow を hidden から auto へ動的に切り替える。
    /// WKWebView はこの変化をユーザースクロール可能領域として登録しない
    /// ことがあり、ホイールや2本指スワイプでスクロールできない。
    /// シェルがコンテンツ描画後に送る `html-preview-resize` を合図に、
    /// iframe の幅を 1px 変えて戻し、再レイアウトで領域を登録させる。
    private static let htmlPreviewScrollNudgeScript = """
    (() => {
      if (window.__polyphonyHtmlPreviewNudgeInstalled) return;
      window.__polyphonyHtmlPreviewNudgeInstalled = true;
      const HOST = 'htmlpreview.s.metaaiusercontent.com';
      const states = new WeakMap();

      const stateFor = (el) => {
        let state = states.get(el);
        if (!state) {
          state = { timers: [], done: false, lastNudgeAt: 0 };
          states.set(el, state);
        }
        return state;
      };

      const isPreviewFrame = (el) => {
        if (!el || el.tagName !== 'IFRAME') return false;
        try {
          const url = new URL(el.src, location.href);
          return url.hostname === HOST && url.searchParams.get('scrollable') === '1';
        } catch (e) {
          return false;
        }
      };

      const nudge = (el, isFinal) => {
        if (!isPreviewFrame(el)) return;
        const state = stateFor(el);
        if (isFinal) {
          state.timers.forEach((timer) => clearTimeout(timer));
          state.timers = [];
          if (state.done) return;
          state.done = true;
        }
        const now = Date.now();
        if (now - state.lastNudgeAt < 250) return;
        state.lastNudgeAt = now;
        let width = 0;
        try {
          width = el.getBoundingClientRect().width;
        } catch (e) {
          return;
        }
        if (!(width > 0)) return;
        const previousWidth = el.style.width;
        try {
          el.style.width = (width - 1) + 'px';
          requestAnimationFrame(() => {
            requestAnimationFrame(() => {
              el.style.width = previousWidth;
            });
          });
        } catch (e) {
          el.style.width = previousWidth;
        }
      };

      // シェルはコンテンツの高さが確定したときに html-preview-resize を送る。
      // sandbox により origin は "null" になるため、source の一致で対象を特定する。
      window.addEventListener('message', (event) => {
        const data = event.data;
        if (!data || data.type !== 'html-preview-resize') return;
        const frames = document.querySelectorAll('iframe');
        for (const frame of frames) {
          if (frame.contentWindow === event.source) {
            nudge(frame, true);
            break;
          }
        }
      }, false);

      // メッセージを取りこぼした場合の保険。コンテンツ描画前のこともあるため
      // done にはせず、複数回試す。
      const scheduleFallback = (el) => {
        const state = stateFor(el);
        [600, 1800, 3500].forEach((delay) => {
          state.timers.push(setTimeout(() => nudge(el, false), delay));
        });
      };

      const observer = new MutationObserver((mutations) => {
        for (const mutation of mutations) {
          for (const node of mutation.addedNodes || []) {
            if (!(node instanceof Element)) continue;
            if (isPreviewFrame(node)) {
              scheduleFallback(node);
            } else if (node.querySelectorAll) {
              node.querySelectorAll('iframe').forEach((el) => {
                if (isPreviewFrame(el)) scheduleFallback(el);
              });
            }
          }
        }
      });
      observer.observe(document.documentElement, { childList: true, subtree: true });
    })();
    """

    private func fail(_ error: Error, url: URL?, callback: NavigationFailureCallback) {
        // 自前のポリシー判定によるキャンセル（WebKitErrorDomain 102）と、
        // 戻る・進むのキャッシュ読み込みなどで WebKit が中断したナビゲーション
        // （NSURLErrorDomain -999）。どちらも失敗ではないため、エラー画面を出さない。
        if let cancellation = NavigationErrorPolicy.cancellation(for: error) {
            navigationLogger.debug(
                "ignored \(cancellation.rawValue, privacy: .public) callback=\(callback.rawValue, privacy: .public) host=\(url?.host ?? "-", privacy: .public)"
            )
            // 別のナビゲーションが進行中なら、その読み込み状態を保つ。
            isLoading = webView.isLoading
            refreshNavigationState()
            return
        }

        let nsError = error as NSError
        let failingURL = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL
        let failingHost = failingURL?.host ?? "-"
        navigationLogger.error(
            "fail callback=\(callback.rawValue, privacy: .public) domain=\(nsError.domain, privacy: .public) code=\(nsError.code) host=\(failingHost, privacy: .public) current=\(url?.host ?? "-", privacy: .public)"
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

        // `<a download>` によるダウンロード。blob: のメインフレームでも
        // 表示遷移ではなく保存として扱う。通常の blob: 遷移はこの後
        // URLPolicy が引き続き拒否する。
        if navigationAction.shouldPerformDownload {
            downloadLogger.info(
                "navigationAction scheme=\(url.scheme ?? "-", privacy: .public) host=\(url.host ?? "-", privacy: .public) frame=\(frameKind, privacy: .public) type=\(navigationAction.navigationType.rawValue) shouldPerform=true"
            )
            decisionHandler(.download)
            return
        }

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

    #if os(macOS)
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        let response = navigationResponse.response
        let mime = response.mimeType ?? "-"
        let isAttachment = Self.isAttachmentResponse(response)

        if navigationResponse.isForMainFrame,
           (!navigationResponse.canShowMIMEType || isAttachment) {
            downloadLogger.debug(
                "response download mime=\(mime, privacy: .public) canShow=\(navigationResponse.canShowMIMEType) attachment=\(isAttachment)"
            )
            decisionHandler(.download)
            return
        }

        decisionHandler(.allow)
    }

    private static func isAttachmentResponse(_ response: URLResponse) -> Bool {
        guard let http = response as? HTTPURLResponse,
              let disposition = http.value(forHTTPHeaderField: "Content-Disposition")
        else {
            return false
        }
        return disposition.lowercased().contains("attachment")
    }
    #endif

    func webView(
        _ webView: WKWebView,
        navigationAction: WKNavigationAction,
        didBecome download: WKDownload
    ) {
        download.delegate = self
        let url = navigationAction.request.url
        downloadLogger.debug(
            "action became download scheme=\(url?.scheme ?? "-", privacy: .public) host=\(url?.host ?? "-", privacy: .public) shouldPerform=\(navigationAction.shouldPerformDownload)"
        )
    }

    func webView(
        _ webView: WKWebView,
        navigationResponse: WKNavigationResponse,
        didBecome download: WKDownload
    ) {
        download.delegate = self
        downloadLogger.debug(
            "response became download mime=\(navigationResponse.response.mimeType ?? "-", privacy: .public) canShow=\(navigationResponse.canShowMIMEType)"
        )
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        navigationLogger.debug("start host=\(webView.url?.host ?? "-", privacy: .public)")
        // M10-1 診断用（M10-2 で削除する）。
        logTitleDiagnostic("didStartProvisional")
        isLoading = true
        errorMessage = nil
        failedURL = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // M10-1 診断用（M10-2 で削除する）。
        logTitleDiagnostic("didCommit")
        refreshNavigationState()
        applyEnterNewlineSetting()
        updateCurrentURL(webView.url)
        updatePageTitleFromNavigation()
        onURLChange?(webView.url)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // M10-1 診断用（M10-2 で削除する）。
        logTitleDiagnostic("didFinish")
        isLoading = false
        refreshNavigationState()
        applyEnterNewlineSetting()
        updateCurrentURL(webView.url)
        updatePageTitleFromNavigation()
        onURLChange?(webView.url)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error, url: webView.url, callback: .committed)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        fail(error, url: webView.url, callback: .provisional)
    }
}

extension WebViewModel: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping @MainActor (URL?) -> Void
    ) {
        let sanitized = DownloadDestination.sanitizedFilename(suggestedFilename)

        #if os(macOS)
        let directory = downloadsDirectory
        let destination = DownloadDestination.uniqueFileURL(
            in: directory,
            filename: sanitized,
            reservedPaths: reservedDownloadPaths
        )
        let destinationKind = "downloads"
        #elseif os(iOS)
        // iOS は ~/Downloads に直接書き込めないため、ダウンロードごとに
        // 一時ディレクトリを作り、共有シートで保存先を選んでもらう。
        let directory = Self.makeTemporaryDownloadDirectory()
        let destination = DownloadDestination.uniqueFileURL(
            in: directory,
            filename: sanitized
        )
        let destinationKind = "temporary"
        #endif

        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        } catch {
            let nsError = error as NSError
            downloadLogger.error(
                "destination failed domain=\(nsError.domain, privacy: .public) code=\(nsError.code)"
            )
            completionHandler(nil)
            return
        }

        #if os(macOS)
        reservedDownloadPaths.insert(destination.path)
        #endif
        downloadDestinations[ObjectIdentifier(download)] = destination
        downloadLogger.info(
            "destination kind=\(destinationKind, privacy: .public) mime=\(response.mimeType ?? "-", privacy: .public) expected=\(response.expectedContentLength) file=\(destination.lastPathComponent, privacy: .private) deduplicated=\(sanitized != suggestedFilename || destination.lastPathComponent != sanitized)"
        )
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard let destination = downloadDestinations.removeValue(forKey: key) else {
            downloadLogger.info("finished destination=unknown")
            return
        }

        #if os(macOS)
        reservedDownloadPaths.remove(destination.path)
        #endif
        let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        downloadLogger.info(
            "finished bytes=\(size) file=\(destination.lastPathComponent, privacy: .private)"
        )
        onDownloadCompleted?(.success(destination))
    }

    func download(
        _ download: WKDownload,
        didFailWithError error: Error,
        resumeData: Data?
    ) {
        let key = ObjectIdentifier(download)
        let destination = downloadDestinations.removeValue(forKey: key)
        if let destination {
            #if os(macOS)
            reservedDownloadPaths.remove(destination.path)
            #elseif os(iOS)
            // 失敗したダウンロードの一時ディレクトリを残さない。
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
            #endif
        }

        let nsError = error as NSError
        downloadLogger.error(
            "failed domain=\(nsError.domain, privacy: .public) code=\(nsError.code) resumeData=\(resumeData?.count ?? 0) file=\(destination?.lastPathComponent ?? "-", privacy: .private)"
        )
        onDownloadCompleted?(.failure(error))
    }

    #if os(iOS)
    private static func makeTemporaryDownloadDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("PolyphonyDownloads", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }
    #endif
}

extension WebViewModel: WKScriptMessageHandler {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        if message.name == Self.titleDiagnosticMessageHandlerName {
            // M10-1 診断用（M10-2 で削除する）。
            let payload = message.body as? String ?? "-"
            switch payload {
            case "pageshow:1":
                logTitleDiagnostic("pageshow", extra: "persisted=true")
            case "pageshow:0":
                logTitleDiagnostic("pageshow", extra: "persisted=false")
            case "popstate":
                logTitleDiagnostic("popstate")
            default:
                logTitleDiagnostic("unknownDiagnostic")
            }
            return
        }
        guard message.name == Self.titleMessageHandlerName else { return }
        let rawMessage = message.body as? String
        let trimmed = rawMessage?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = (trimmed?.isEmpty == false) ? trimmed : nil
        // M10-1 診断用（M10-2 で削除する）。
        logTitleDiagnostic(
            "titleMessage",
            extra: "receivedPresent=\(rawMessage != nil) receivedLen=\(rawMessage?.count ?? 0) willChange=\(normalized != pageTitle)"
        )
        updatePageTitle(rawMessage, source: "message")
    }
}

extension WebViewModel: WKUIDelegate {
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
            surface: mode == .museAccount ? .account : .browser,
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
        let requestedURL = navigationAction.request.url ?? URL(string: "about:blank")!

        navigationLogger.debug(
            "newWindow scheme=\(requestedURL.scheme ?? "-", privacy: .public) host=\(requestedURL.host ?? "-", privacy: .public) type=\(navigationAction.navigationType.rawValue)"
        )

        if mode == .browser {
            if BrowserNavigationPolicy.isAllowed(requestedURL) {
                webView.load(navigationAction.request)
            }
            return nil
        }

        // ポップアップ対象なら、プレゼンタ未設定でもブラウザタブへ
        // フォールバックせず nil を返す（Muse はハンドルが必要）。
        if PopupNavigationPolicy.isPopupCandidate(
            url: requestedURL,
            navigationType: navigationAction.navigationType
        ) {
            return makePopupIfNeeded(
                url: requestedURL,
                navigationType: navigationAction.navigationType,
                configuration: configuration,
                windowFeatures: windowFeatures
            )
        }

        switch URLPolicy.accountIntent(for: requestedURL, isMainFrame: true) {
        case .allow:
            // about:blank の新しいウィンドウは従来どおり開かない。
            if URLPolicy.isAllowed(requestedURL) {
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

extension WebViewModel: PopupHosting {
    var hostWebView: WKWebView {
        webView
    }

    func attachPopup(_ popup: PopupWebSession) {
        popups[popup.id] = popup
    }

    func detachPopup(_ popup: PopupWebSession) {
        popups.removeValue(forKey: popup.id)
    }
}
