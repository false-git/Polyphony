import SwiftUI

struct BrowserWebView: View {
    @ObservedObject var model: WebViewModel

    var body: some View {
        VStack(spacing: 0) {
            BrowserLocationBar(model: model)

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
