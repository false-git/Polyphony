import SwiftUI

struct BrowserWebView: View {
    @ObservedObject var model: WebViewModel
    let onAddTab: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            BrowserLocationBar(model: model, onAddTab: onAddTab)

            Divider()

            ZStack {
                WebView(model: model)

                if let message = model.errorMessage {
                    LoadErrorView(
                        message: message,
                        failedURL: model.failedURL,
                        onRetry: model.retry,
                        onHome: nil
                    )
                }
            }
        }
    }
}
