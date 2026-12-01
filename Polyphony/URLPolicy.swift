import Foundation

/// アカウントタブでの遷移の扱い。
enum AccountNavigationIntent: Equatable {
    /// アカウントタブ内でそのまま開く。
    case allow
    /// 新しいブラウザタブを作成して開く。
    case openInBrowserTab(URL)
    /// どこにも開かない。
    case block
}

/// アプリ内で開いてよい URL と、アカウントタブでの遷移意図を判定する。
enum URLPolicy {
    /// ログイン導線で確認済みのドメイン。Muse 本体と Meta 系ログイン
    /// （`auth.meta.com`、Facebook、Instagram を含む）。
    private static let allowedHostSuffixes = [
        "muse.ai",
        "facebook.com",
        "instagram.com",
        "meta.com",
    ]

    /// Muse・ログインプロバイダなど、アカウントタブ内で開いてよい URL。
    static func isAllowed(_ url: URL) -> Bool {
        guard isWebURL(url), let host = url.host?.lowercased() else {
            return false
        }

        return allowedHostSuffixes.contains { suffix in
            host == suffix || host.hasSuffix("." + suffix)
        }
    }

    /// アカウントタブの遷移をどう扱うか決める。
    ///
    /// メインフレームの許可ドメイン外 http/https は新しいブラウザタブで開く。
    /// サブフレームは Muse の埋め込み（ログイン部品・決済・動画など）を壊さない
    /// よう、http/https をそのまま許可する。http/https 以外は開かない。
    static func accountIntent(for url: URL, isMainFrame: Bool) -> AccountNavigationIntent {
        guard let scheme = url.scheme?.lowercased() else {
            return .block
        }

        if scheme == "about", url.absoluteString == "about:blank" {
            return .allow
        }

        if scheme == "blob" {
            // Muse のスペースは、許可ドメインが生成した blob: をサブフレームで使う。
            // メインフレームの blob: は開かない。
            return !isMainFrame && isAllowedBlob(url) ? .allow : .block
        }

        guard scheme == "http" || scheme == "https" else {
            return .block
        }

        if isAllowed(url) {
            return .allow
        }

        return isMainFrame ? .openInBrowserTab(url) : .allow
    }

    /// `blob:https://muse.ai/...` の元 URL が許可ドメインかどうか。
    private static func isAllowedBlob(_ url: URL) -> Bool {
        let raw = url.absoluteString
        guard raw.hasPrefix("blob:") else { return false }
        let inner = String(raw.dropFirst("blob:".count))
        guard let innerURL = URL(string: inner) else { return false }
        return isAllowed(innerURL)
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else {
            return false
        }
        return scheme == "http" || scheme == "https"
    }
}
