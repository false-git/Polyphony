import Foundation

/// ブラウザタブ UUID ごとの最後の URL を保存する。
///
/// アカウント用の `LastURLStore` とはキーも復元条件も分ける。ブラウザタブでは
/// 任意の http/https ページを復元できる。
final class BrowserLastURLStore {
    static let keyPrefix = "polyphony.browserTab.lastURL."

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func lastURL(for id: UUID) -> URL? {
        guard let raw = defaults.string(forKey: key(for: id)),
              raw.count <= BrowserURLRestorePolicy.maxURLLength,
              let url = URL(string: raw),
              BrowserURLRestorePolicy.isRestorable(url) else {
            return nil
        }
        return url
    }

    func setLastURL(_ url: URL?, for id: UUID) {
        guard let url, BrowserURLRestorePolicy.isRestorable(url) else { return }
        defaults.set(url.absoluteString, forKey: key(for: id))
    }

    func removeLastURL(for id: UUID) {
        defaults.removeObject(forKey: key(for: id))
    }

    private func key(for id: UUID) -> String {
        Self.keyPrefix + id.uuidString
    }
}
