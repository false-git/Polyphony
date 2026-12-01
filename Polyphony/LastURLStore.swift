import Foundation

enum URLRestorePolicy {
    static let maxURLLength = 2048

    static func isRestorable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased() else {
            return false
        }

        guard isMuseHost(host) else { return false }
        guard url.absoluteString.count <= maxURLLength else { return false }

        let components = url.pathComponents.map { $0.lowercased() }
        let loginComponents: Set<String> = ["login", "signin", "auth", "oauth", "logout"]
        if components.contains(where: { loginComponents.contains($0) }) {
            return false
        }

        return true
    }

    private static func isMuseHost(_ host: String) -> Bool {
        if host.hasPrefix("auth.") || host.contains(".auth.") {
            return false
        }
        return host == "muse.ai" || host.hasSuffix(".muse.ai")
    }
}

/// アカウント UUID ごとの最後の Muse ページ URL を保存する。
final class LastURLStore {
    static let keyPrefix = "polyphony.lastURL."

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func lastURL(for id: UUID) -> URL? {
        guard let raw = defaults.string(forKey: key(for: id)),
              raw.count <= URLRestorePolicy.maxURLLength,
              let url = URL(string: raw),
              URLRestorePolicy.isRestorable(url) else {
            return nil
        }
        return url
    }

    func setLastURL(_ url: URL?, for id: UUID) {
        guard let url, URLRestorePolicy.isRestorable(url) else { return }
        defaults.set(url.absoluteString, forKey: key(for: id))
    }

    func removeLastURL(for id: UUID) {
        defaults.removeObject(forKey: key(for: id))
    }

    private func key(for id: UUID) -> String {
        Self.keyPrefix + id.uuidString
    }
}
