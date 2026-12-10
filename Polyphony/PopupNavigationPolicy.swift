import Foundation
import WebKit

/// ポップアップ内の遷移をどう扱うか。
enum PopupNavigationDecision: Equatable {
    case allow
    case block
}

/// アカウントタブのポップアップを開く条件と、ポップアップ内の
/// ナビゲーションポリシーを判定する純粋関数。
///
/// アカウントタブ本体は `URLPolicy` で許可ドメインを絞るが、ポップアップは
/// OAuth のリダイレクトを追うため、https のメインフレームを任意ホストで
/// 許可する。http のメインフレームと危険なスキームは拒否する。
enum PopupNavigationPolicy {
    /// 親アカウントタブを深さ 0 とし、子ポップアップの最大深さ。
    static let maximumDepth = 3

    /// 新しいウィンドウ要求をポップアップの候補として扱うか。
    ///
    /// - `about:blank` はナビゲーション種別を問わない。
    /// - https はスクリプトの `window.open`（`.other`）だけを候補にする。
    ///   `target=_blank` リンクの既存挙動を変えないため。
    /// - ポップアップ自身が開く子ウィンドウでは、https を種別問わず候補にする。
    static func isPopupCandidate(
        url: URL?,
        navigationType: WKNavigationType,
        allowsAnyHTTPSNavigation: Bool = false
    ) -> Bool {
        guard let url else {
            // URL がない要求は about:blank とみなす。
            return true
        }

        if isAboutBlank(url) {
            return true
        }

        guard url.scheme?.lowercased() == "https" else {
            return false
        }

        return allowsAnyHTTPSNavigation || navigationType == .other
    }

    /// アカウントタブでポップアップを生成すべきか。
    static func shouldOpenPopup(
        url: URL?,
        navigationType: WKNavigationType,
        hasPresenter: Bool,
        mode: WebViewMode,
        allowsAnyHTTPSNavigation: Bool = false
    ) -> Bool {
        guard mode == .museAccount, hasPresenter else { return false }
        return isPopupCandidate(
            url: url,
            navigationType: navigationType,
            allowsAnyHTTPSNavigation: allowsAnyHTTPSNavigation
        )
    }

    /// ポップアップ内の遷移を許可するか。
    static func decision(for url: URL, isMainFrame: Bool) -> PopupNavigationDecision {
        guard let scheme = url.scheme?.lowercased() else {
            return .block
        }

        if scheme == "about", url.absoluteString == "about:blank" {
            return .allow
        }

        if scheme == "blob" {
            // blob: は元 URL が http/https のサブフレームだけ許可する。
            return !isMainFrame && isWebBlob(url) ? .allow : .block
        }

        switch scheme {
        case "https":
            return .allow
        case "http":
            return isMainFrame ? .block : .allow
        default:
            return .block
        }
    }

    /// 子ポップアップを作れる深さか。
    static func canCreatePopup(atDepth depth: Int) -> Bool {
        depth >= 1 && depth <= maximumDepth
    }

    private static func isAboutBlank(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "about" && url.absoluteString == "about:blank"
    }

    private static func isWebBlob(_ url: URL) -> Bool {
        let raw = url.absoluteString
        guard raw.hasPrefix("blob:") else { return false }
        let inner = String(raw.dropFirst("blob:".count))
        guard let innerURL = URL(string: inner),
              let scheme = innerURL.scheme?.lowercased()
        else {
            return false
        }
        return scheme == "http" || scheme == "https"
    }
}
