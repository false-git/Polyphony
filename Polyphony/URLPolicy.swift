import Foundation

/// アプリ内で開いてよい URL と、外部ブラウザへ渡す URL を判定する。
enum URLPolicy {
    enum Disposition: Equatable {
        /// WebView 内でそのまま読み込む。
        case allow
        /// 既定ブラウザへ渡し、WebView の読み込みはキャンセルする。
        case openExternally
        /// どこにも開かない。
        case block
    }

    /// ログイン導線で確認済みのドメイン。Muse 本体と Meta 系ログイン
    /// （`auth.meta.com`、Facebook、Instagram を含む）。
    private static let allowedHostSuffixes = [
        "muse.ai",
        "facebook.com",
        "instagram.com",
        "meta.com",
    ]

    /// Muse・ログインプロバイダなど、アプリ内で開いてよい URL。
    static func isAllowed(_ url: URL) -> Bool {
        guard isWebURL(url), let host = url.host?.lowercased() else {
            return false
        }

        return allowedHostSuffixes.contains { suffix in
            host == suffix || host.hasSuffix("." + suffix)
        }
    }

    /// 既定ブラウザへ渡してよい URL。http/https 以外は渡さない。
    static func canOpenExternally(_ url: URL) -> Bool {
        isWebURL(url)
    }

    /// ナビゲーションをどう扱うか決める。
    ///
    /// メインフレームの外部遷移だけをブラウザへ渡す。サブフレームは
    /// Muse の埋め込み（ログイン部品・決済・動画など）を壊さないよう、
    /// http/https をそのまま許可する。
    static func disposition(for url: URL, isMainFrame: Bool) -> Disposition {
        guard let scheme = url.scheme?.lowercased() else {
            return .block
        }

        if scheme == "about", url.absoluteString == "about:blank" {
            return .allow
        }

        guard scheme == "http" || scheme == "https" else {
            return .block
        }

        if isAllowed(url) {
            return .allow
        }

        return isMainFrame ? .openExternally : .allow
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else {
            return false
        }
        return scheme == "http" || scheme == "https"
    }
}
