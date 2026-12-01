import Foundation

/// ブラウザタブで保存・復元してよい URL の条件。
enum BrowserURLRestorePolicy {
    static let maxURLLength = 2048

    static func isRestorable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty,
              url.absoluteString.count <= maxURLLength else {
            return false
        }
        return true
    }
}

/// ブラウザタブ内で遷移を許可する URL の条件。
enum BrowserNavigationPolicy {
    static func isAllowed(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        if scheme == "about" {
            return url.absoluteString == "about:blank"
        }
        if scheme == "blob" {
            // blob: の元 URL が http/https なら、通常のブラウザと同じく許可する。
            let raw = url.absoluteString
            guard raw.hasPrefix("blob:") else { return false }
            let inner = String(raw.dropFirst("blob:".count))
            guard let innerURL = URL(string: inner),
                  let innerScheme = innerURL.scheme?.lowercased() else {
                return false
            }
            return innerScheme == "http" || innerScheme == "https"
        }
        return scheme == "http" || scheme == "https"
    }
}

/// ロケーションバーの入力を URL に変換する。
///
/// - 前後の空白は除去する。
/// - `http://` / `https://` があればそのまま使う。
/// - スキームなしは `https://` を補完する。
/// - それ以外のスキーム、ホストなし、空白を含む入力は拒否する。
enum BrowserURLResolver {
    static let maxURLLength = BrowserURLRestorePolicy.maxURLLength

    static func resolve(_ input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= maxURLLength,
              !trimmed.contains(where: \.isWhitespace) else {
            return nil
        }

        let lowercased = trimmed.lowercased()
        let candidate: String

        if lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://") {
            candidate = trimmed
        } else if trimmed.contains("://") {
            // ftp:// など、http/https 以外の明示的なスキーム。
            return nil
        } else if hasNonWebScheme(trimmed) {
            return nil
        } else {
            candidate = "https://" + trimmed
        }

        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty,
              let url = components.url,
              url.absoluteString.count <= maxURLLength else {
            return nil
        }

        return url
    }

    /// `mailto:` や `javascript:` のような非 Web スキームを拒否する。
    /// `localhost:3000` のような host:port はスキームなしとして扱う。
    private static func hasNonWebScheme(_ input: String) -> Bool {
        guard let colon = input.firstIndex(of: ":"),
              let scheme = URLComponents(string: input)?.scheme,
              !scheme.isEmpty else {
            return false
        }

        let suffix = input[input.index(after: colon)...]
        return !(suffix.first?.isNumber ?? false)
    }
}
