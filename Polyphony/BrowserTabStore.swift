import Combine
import Foundation

enum BrowserTabCloseResult: Equatable {
    case removed
    case replacedWithEmpty(BrowserTab)
    case notFound
}

struct BrowserTab: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var title: String?
    let createdAt: Date

    init(id: UUID, createdAt: Date, title: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.title = title
    }

    /// タブに表示する名前。title が空なら「ブラウザ N」。
    func displayTitle(fallbackIndex: Int) -> String {
        let fallback = "ブラウザ \(fallbackIndex + 1)"
        guard let title else { return fallback }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}

/// ブラウザタブの一覧と選択状態を UserDefaults に保存する。
///
/// ブラウザタブはアカウントの 5 件上限には数えない。初回起動でも自動作成しない。
final class BrowserTabStore: ObservableObject {
    enum Key {
        static let tabs = "polyphony.browserTabs"
        static let selectedTabID = "polyphony.selectedBrowserTabID"
        static let unreadableTabsPrefix = "polyphony.browserTabs.unreadable."
    }

    @Published private(set) var tabs: [BrowserTab] = []
    @Published private(set) var selectedTabID: UUID?

    private let defaults: UserDefaults

    var currentTab: BrowserTab? {
        if let selectedTabID,
           let selected = tabs.first(where: { $0.id == selectedTabID }) {
            return selected
        }
        return tabs.first
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    @discardableResult
    func add() -> BrowserTab {
        let tab = BrowserTab(id: UUID(), createdAt: Date())
        tabs.append(tab)
        selectedTabID = tab.id
        persist()
        return tab
    }

    /// 起動時に保存済みタブが無い場合だけ、空のブラウザタブを 1 枚作る。
    @discardableResult
    func ensureAtLeastOneTab() -> BrowserTab? {
        guard tabs.isEmpty else { return nil }

        let tab = BrowserTab(id: UUID(), createdAt: Date())
        tabs = [tab]
        selectedTabID = tab.id
        persist()
        return tab
    }

    func select(id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        guard selectedTabID != id else { return }
        selectedTabID = id
        persistSelection()
    }

    func updateTitle(_ raw: String?, for id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (trimmed?.isEmpty == false) ? trimmed : nil
        guard tabs[index].title != title else { return }
        tabs[index].title = title
        persistTabs()
    }

    /// タブを閉じる。選択中なら次のタブ、なければ直前のタブへ移る。
    /// 最後の1枚を閉じた場合は、空のブラウザタブを1枚作成して選択する。
    @discardableResult
    func close(id: UUID) -> BrowserTabCloseResult {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else {
            return .notFound
        }

        let wasSelected = selectedTabID == id
        tabs.remove(at: index)

        if tabs.isEmpty {
            let replacement = BrowserTab(id: UUID(), createdAt: Date())
            tabs = [replacement]
            selectedTabID = replacement.id
            persist()
            return .replacedWithEmpty(replacement)
        }

        if wasSelected {
            selectedTabID = tabs[min(index, tabs.count - 1)].id
        }

        persist()
        return .removed
    }

    private func load() {
        guard let data = defaults.data(forKey: Key.tabs) else {
            tabs = []
            selectedTabID = nil
            return
        }

        guard let decoded = try? JSONDecoder().decode([BrowserTab].self, from: data) else {
            defaults.set(data, forKey: Key.unreadableTabsPrefix + UUID().uuidString)
            tabs = []
            selectedTabID = nil
            return
        }

        tabs = decoded

        if tabs.isEmpty {
            selectedTabID = nil
            persistSelection()
            return
        }

        if let raw = defaults.string(forKey: Key.selectedTabID),
           let id = UUID(uuidString: raw),
           tabs.contains(where: { $0.id == id }) {
            selectedTabID = id
        } else {
            selectedTabID = tabs.first?.id
            persistSelection()
        }
    }

    private func persist() {
        persistTabs()
        persistSelection()
    }

    private func persistTabs() {
        guard let data = try? JSONEncoder().encode(tabs) else { return }
        defaults.set(data, forKey: Key.tabs)
    }

    private func persistSelection() {
        if let selectedTabID {
            defaults.set(selectedTabID.uuidString, forKey: Key.selectedTabID)
        } else {
            defaults.removeObject(forKey: Key.selectedTabID)
        }
    }
}
