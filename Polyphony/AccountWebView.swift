import SwiftUI
import WebKit

struct AccountWebView: View {
    @ObservedObject var model: WebViewModel

    var body: some View {
        VStack(spacing: 0) {
            AccountControlBar(model: model)

            Divider()

            ZStack {
                WebView(model: model)

                if let message = model.errorMessage {
                    LoadErrorView(
                        message: message,
                        failedURL: model.failedURL,
                        onRetry: model.retry,
                        onHome: model.loadHome
                    )
                }
            }
        }
    }
}

struct LoadErrorView: View {
    let message: String
    let failedURL: URL?
    let onRetry: () -> Void
    let onHome: (() -> Void)?

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)

            Text("ページを読み込めませんでした")
                .font(.title3.weight(.semibold))

            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)

            if let failedURL {
                Text(failedURL.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }

            HStack {
                Button("再読み込み", action: onRetry)
                    .keyboardShortcut(.defaultAction)
                if let onHome {
                    Button("ホーム", action: onHome)
                }
            }
        }
        .padding(32)
        .frame(maxWidth: 480)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(radius: 12, y: 4)
        .padding(24)
    }
}
