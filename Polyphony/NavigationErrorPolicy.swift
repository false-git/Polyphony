import Foundation

/// エラー画面を出さない「キャンセル」の種類。
enum NavigationCancellation: String, Equatable, Sendable {
    /// 自前のポリシー判定でキャンセルしたナビゲーション（`WebKitErrorDomain` 102）。
    case policy = "policy cancellation"
    /// WebKit がナビゲーションを中断した（`NSURLErrorDomain` -999）。
    case url = "url cancellation"
}

/// ナビゲーションの失敗として表示しないエラーを判定する。
///
/// ドメインとコードの両方で判定する。コードだけで判定すると、別ドメインの
/// 同じ数値を誤って抑止するため。
enum NavigationErrorPolicy {
    static let webKitPolicyCancellationCode = 102

    static func cancellation(for error: Error) -> NavigationCancellation? {
        let nsError = error as NSError
        if nsError.domain == "WebKitErrorDomain",
           nsError.code == webKitPolicyCancellationCode {
            return .policy
        }
        if nsError.domain == NSURLErrorDomain,
           nsError.code == NSURLErrorCancelled {
            return .url
        }
        return nil
    }
}
