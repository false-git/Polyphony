import Foundation

/// アカウントタブの外部リンクを、新しいブラウザタブで開く。
@MainActor
struct BrowserTabOpener {
    let browserTabs: BrowserTabStore
    let browserSessionStore: BrowserSessionStore
    let tabSelection: TabSelectionStore

    @discardableResult
    func open(_ url: URL) -> BrowserTab? {
        guard BrowserNavigationPolicy.isAllowed(url),
              BrowserURLRestorePolicy.isRestorable(url) else {
            return nil
        }

        let tab = browserTabs.add()
        browserSessionStore.setInitialURL(url, for: tab.id)
        tabSelection.select(.browser(tab.id))
        return tab
    }
}
