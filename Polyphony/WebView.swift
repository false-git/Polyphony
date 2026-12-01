import SwiftUI
import WebKit

struct WebView: NSViewRepresentable {
    @ObservedObject var model: WebViewModel

    func makeNSView(context: Context) -> WKWebView {
        // アカウント切替で同じ WKWebView を別の親へ付け替えるため、
        // 追加前に古い親から外す。
        model.webView.removeFromSuperview()
        // makeNSView はビュー更新中に呼ばれる。loadInitialPageIfNeeded は
        // @Published の currentURL 等を更新するため、次の main actor ターンへ
        // 遅延して "Publishing changes from within view updates" を避ける。
        Task { @MainActor in
            await Task.yield()
            model.loadInitialPageIfNeeded()
        }
        return model.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
