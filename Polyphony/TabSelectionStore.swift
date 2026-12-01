import Combine
import Foundation

enum AppTab: Equatable, Hashable, Sendable {
    case account(UUID)
    case browser(UUID)
}

/// アカウントタブとブラウザタブのどちらを表示しているかを保持する。
final class TabSelectionStore: ObservableObject {
    enum Key {
        static let activeTab = "polyphony.activeTab"
    }

    @Published private(set) var active: AppTab?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.active = Self.decode(defaults.string(forKey: Key.activeTab))
    }

    var isAccountActive: Bool {
        if case .account = active {
            return true
        }
        return false
    }

    func select(_ tab: AppTab?) {
        guard active != tab else { return }
        active = tab
        persist()
    }

    /// 起動時やタブ削除後に、存在するタブへ選択を合わせる。
    ///
    /// 優先順位：現在の選択（有効なら維持）→ 選択中アカウント → 先頭アカウント →
    /// 選択中ブラウザタブ → 先頭ブラウザタブ → なし。
    func reconcile(
        accounts: [Account],
        selectedAccountID: UUID?,
        browserTabs: [BrowserTab],
        selectedBrowserTabID: UUID?
    ) {
        if let active,
           isValid(active, accounts: accounts, browserTabs: browserTabs) {
            return
        }

        if let id = selectedAccountID,
           accounts.contains(where: { $0.id == id }) {
            select(.account(id))
            return
        }

        if let first = accounts.first {
            select(.account(first.id))
            return
        }

        if let id = selectedBrowserTabID,
           browserTabs.contains(where: { $0.id == id }) {
            select(.browser(id))
            return
        }

        if let first = browserTabs.first {
            select(.browser(first.id))
            return
        }

        select(nil)
    }

    private func isValid(
        _ tab: AppTab,
        accounts: [Account],
        browserTabs: [BrowserTab]
    ) -> Bool {
        switch tab {
        case .account(let id):
            return accounts.contains(where: { $0.id == id })
        case .browser(let id):
            return browserTabs.contains(where: { $0.id == id })
        }
    }

    private func persist() {
        guard let active else {
            defaults.removeObject(forKey: Key.activeTab)
            return
        }

        switch active {
        case .account(let id):
            defaults.set("account:\(id.uuidString)", forKey: Key.activeTab)
        case .browser(let id):
            defaults.set("browser:\(id.uuidString)", forKey: Key.activeTab)
        }
    }

    private static func decode(_ raw: String?) -> AppTab? {
        guard let raw else { return nil }
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[1]) else {
            return nil
        }

        switch parts[0] {
        case "account":
            return .account(id)
        case "browser":
            return .browser(id)
        default:
            return nil
        }
    }
}
