import Foundation
import WebKit

@MainActor
final class AccountSession {
    let id: UUID
    let model: WebViewModel

    private let lastURLStore: LastURLStore
    private var pendingSave: Task<Void, Never>?
    private var pendingURL: URL?

    init(id: UUID, lastURLStore: LastURLStore) {
        self.id = id
        self.lastURLStore = lastURLStore

        let initialURL = lastURLStore.lastURL(for: id)
        self.model = WebViewModel(
            dataStore: WKWebsiteDataStore(forIdentifier: id),
            initialURL: initialURL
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

    private func scheduleSave(_ url: URL?) {
        // 認証画面や外部 URL は保存しない。無効な URL で有効な保留を消さない。
        guard let url, URLRestorePolicy.isRestorable(url) else { return }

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

/// アカウント UUID ごとに WebView と ViewModel を保持する。
///
/// M2-2 ではセッションを破棄しない。削除時の破棄は M2-3 で扱う。
@MainActor
final class AccountSessionStore {
    private var sessions: [UUID: AccountSession] = [:]
    private let lastURLStore: LastURLStore
    private(set) var isEnterNewlineEnabled = true
    private var openInBrowserTabHandler: ((URL) -> Void)?
    private var popupPresenter: (any PopupPresenting)?

    init(lastURLStore: LastURLStore = LastURLStore()) {
        self.lastURLStore = lastURLStore
    }

    func session(for id: UUID) -> AccountSession {
        if let existing = sessions[id] {
            return existing
        }
        let session = AccountSession(id: id, lastURLStore: lastURLStore)
        session.model.setEnterNewlineEnabled(isEnterNewlineEnabled)
        session.model.setOpenInBrowserTabHandler(openInBrowserTabHandler)
        session.model.setPopupPresenter(popupPresenter)
        sessions[id] = session
        return session
    }

    func setOpenInBrowserTabHandler(_ handler: ((URL) -> Void)?) {
        openInBrowserTabHandler = handler
        for session in sessions.values {
            session.model.setOpenInBrowserTabHandler(handler)
        }
    }

    func setPopupPresenter(_ presenter: (any PopupPresenting)?) {
        popupPresenter = presenter
        for session in sessions.values {
            session.model.setPopupPresenter(presenter)
        }
    }

    func setEnterNewlineEnabled(_ enabled: Bool) {
        isEnterNewlineEnabled = enabled
        for session in sessions.values {
            session.model.setEnterNewlineEnabled(enabled)
        }
    }

    func closeAllPopups(reason: PopupCloseReason) {
        for session in sessions.values {
            session.model.closeAllPopups(reason: reason)
        }
    }

    @discardableResult
    func removeSession(for id: UUID) -> AccountSession? {
        guard let session = sessions.removeValue(forKey: id) else {
            return nil
        }
        // データストアの削除より先に、そのアカウントのポップアップを閉じる。
        session.model.closeAllPopups(reason: .accountDeleted)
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
