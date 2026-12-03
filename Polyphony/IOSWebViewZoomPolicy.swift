import Foundation

/// iOS 版 WKWebView のピンチズーム設定。
///
/// Safari と同じく、ページの viewport にある `user-scalable` や
/// `maximum-scale` に左右されずに拡大縮小できるようにする。macOS 版には
/// 適用しない（macOS は従来どおり `allowsMagnification` を使う）。
enum IOSWebViewZoomPolicy {
    /// `WKWebViewConfiguration.ignoresViewportScaleLimits` に設定する値。
    ///
    /// 既定値は false で、ページの `user-scalable=no` や `maximum-scale=2`
    /// が優先される。true にすると WebKit がページ側の制限を無視する。
    static let ignoresViewportScaleLimits = true

    /// ピンチ操作の端で弾むかどうか。
    static let bouncesZoom = true

    /// width=device-width のページで WebKit が実際に許容する下限。
    ///
    /// `UIScrollView.minimumZoomScale` を 0.5 にしても、WebKit がページの
    /// 読み込み後に 1.0 へ戻すため、0.5 倍には縮小できない。
    static let effectiveMinimumZoomScale: CGFloat = 1.0

    /// `ignoresViewportScaleLimits = true` のときに WebKit が設定する上限。
    /// ページの `maximum-scale` が 2 でも 5.0 まで拡大できる。
    static let effectiveMaximumZoomScale: CGFloat = 5.0
}
