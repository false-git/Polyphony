import Foundation
import WebKit

@MainActor
final class BrowserSession {
    let id: UUID
    let model: WebViewModel

    private let lastURLStore: BrowserLastURLStore
    private var pendingSave: Task<Void, Never>?
    private var pendingURL: URL?

    init(id: UUID, lastURLStore: BrowserLastURLStore) {
        self.id = id
        self.lastURLStore = lastURLStore
        self.model = WebViewModel(
            dataStore: WKWebsiteDataStore.default(),
            initialURL: lastURLStore.lastURL(for: id),
            mode: .browser
        )
        self.model.setURLChangeHandler { [weak self] url in
            self?.scheduleSave(url)
        }
    }

    func flushLastURL() {
        pendingSave?.cancel()
        let url = pendingURL ?? model.currentURL
        if let url {
            lastURLStore.setLastURL(url, for: id)
        }
    }

    func clearLastURL() {
        pendingSave?.cancel()
        pendingURL = nil
        lastURLStore.removeLastURL(for: id)
    }

    func cancelPendingSave() {
        pendingSave?.cancel()
        pendingSave = nil
        pendingURL = nil
    }

    private func scheduleSave(_ url: URL?) {
        guard let url, BrowserURLRestorePolicy.isRestorable(url) else { return }

        pendingURL = url
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            if let pendingURL = self.pendingURL {
                self.lastURLStore.setLastURL(pendingURL, for: self.id)
            }
        }
    }
}

/// ブラウザタブ UUID ごとに WebView と ViewModel を保持する。
///
/// すべてのブラウザタブは `WKWebsiteDataStore.default()` を共有する。
@MainActor
final class BrowserSessionStore {
    private var sessions: [UUID: BrowserSession] = [:]
    private let lastURLStore: BrowserLastURLStore

    init(lastURLStore: BrowserLastURLStore = BrowserLastURLStore()) {
        self.lastURLStore = lastURLStore
    }

    func session(for id: UUID) -> BrowserSession {
        if let existing = sessions[id] {
            return existing
        }
        let session = BrowserSession(id: id, lastURLStore: lastURLStore)
        sessions[id] = session
        return session
    }

    /// ブラウザタブを作成した直後に、最初に開く URL を保存する。
    func setInitialURL(_ url: URL, for id: UUID) {
        lastURLStore.setLastURL(url, for: id)
    }

    func currentURL(for id: UUID) -> URL? {
        sessions[id]?.model.currentURL
    }

    /// タブは残したまま WKWebView を作り直す。WebKit のページ状態が
    /// 固まった場合のアプリ内リカバリに使う。
    @discardableResult
    func recreateSession(for id: UUID, url: URL?) -> BrowserSession {
        if let old = sessions.removeValue(forKey: id) {
            old.model.webView.stopLoading()
            old.cancelPendingSave()
        }

        if let url, BrowserURLRestorePolicy.isRestorable(url) {
            lastURLStore.setLastURL(url, for: id)
        }

        let session = BrowserSession(id: id, lastURLStore: lastURLStore)
        sessions[id] = session
        return session
    }

    @discardableResult
    func removeSession(for id: UUID) -> BrowserSession? {
        let session = sessions.removeValue(forKey: id)
        if let session {
            session.clearLastURL()
        } else {
            // セッションをまだ作っていないタブでも、保存済みの最終 URL は消す。
            lastURLStore.removeLastURL(for: id)
        }
        return session
    }

    func flushAll() {
        for session in sessions.values {
            session.flushLastURL()
        }
    }

    var retainedSessionCount: Int {
        sessions.count
    }
}
