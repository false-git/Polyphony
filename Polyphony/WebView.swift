import SwiftUI
import WebKit

struct WebView: NSViewRepresentable {
    @ObservedObject var model: WebViewModel

    func makeNSView(context: Context) -> WKWebView {
        // アカウント切替で同じ WKWebView を別の親へ付け替えるため、
        // 追加前に古い親から外す。
        model.webView.removeFromSuperview()
        model.loadInitialPageIfNeeded()
        return model.webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
