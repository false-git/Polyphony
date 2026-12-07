import SwiftUI
import UIKit
import WebKit

struct IOSWebNavigationButtons: View {
    @ObservedObject var model: WebViewModel
    let showsHome: Bool

    var body: some View {
        HStack(spacing: 4) {
            iosButton("chevron.backward", label: "戻る") {
                model.goBack()
            }
            .disabled(!model.canGoBack)

            iosButton("chevron.forward", label: "進む") {
                model.goForward()
            }
            .disabled(!model.canGoForward)

            iosButton("arrow.clockwise", label: "再読み込み") {
                model.reload()
            }

            if showsHome {
                iosButton("house", label: "ホーム") {
                    model.loadHome()
                }
            }
        }
    }

    private func iosButton(
        _ systemName: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct IOSAccountWebView: View {
    @ObservedObject var model: WebViewModel
    let onDownloadCompleted: ((Result<URL, Error>) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                IOSWebNavigationButtons(model: model, showsHome: true)
                Spacer()
                if model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("読み込み中")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(uiColor: .secondarySystemBackground))

            Divider()

            ZStack {
                IOSWebView(model: model, onDownloadCompleted: onDownloadCompleted)

                if let message = model.errorMessage {
                    IOSLoadErrorView(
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

struct IOSBrowserWebView: View {
    @ObservedObject var model: WebViewModel
    let onAddTab: () -> Void
    let onDownloadCompleted: ((Result<URL, Error>) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            IOSBrowserLocationBar(model: model, onAddTab: onAddTab)
            Divider()

            ZStack {
                IOSWebView(model: model, onDownloadCompleted: onDownloadCompleted)

                if let message = model.errorMessage {
                    IOSLoadErrorView(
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

struct IOSBrowserLocationBar: View {
    @ObservedObject var model: WebViewModel
    let onAddTab: () -> Void

    @State private var text = ""
    @State private var inputError: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                IOSWebNavigationButtons(model: model, showsHome: false)

                TextField("URL を入力", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .focused($isFocused)
                    .onSubmit { submit() }
                    .accessibilityLabel("URL")
                    .accessibilityIdentifier("iosBrowserLocationField")

                if model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("読み込み中")
                }

                Button(action: onAddTab) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新しいブラウザタブ")
                .accessibilityIdentifier("iosBrowserLocationAddTab")
            }

            if let inputError {
                Text(inputError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(uiColor: .secondarySystemBackground))
        .onAppear { syncFromModel() }
        .onChange(of: model.currentURL) { _, _ in
            if !isFocused {
                syncFromModel()
            }
        }
        .onChange(of: text) { _, _ in
            inputError = nil
        }
    }

    private func syncFromModel() {
        text = model.currentURL?.absoluteString ?? ""
    }

    private func submit() {
        guard let url = BrowserURLResolver.resolve(text) else {
            inputError = "URL を確認してください（http:// または https://）"
            return
        }

        inputError = nil
        text = url.absoluteString
        isFocused = false
        model.load(url)
    }
}

struct IOSWebView: UIViewRepresentable {
    @ObservedObject var model: WebViewModel
    let onDownloadCompleted: ((Result<URL, Error>) -> Void)?

    func makeUIView(context: Context) -> WKWebView {
        model.onDownloadCompleted = onDownloadCompleted
        model.webView.removeFromSuperview()
        // makeUIView はビュー更新中に呼ばれる。loadInitialPageIfNeeded は
        // @Published の currentURL 等を更新するため、次の main actor ターンへ
        // 遅延して "Publishing changes from within view updates" を避ける。
        Task { @MainActor in
            await Task.yield()
            model.loadInitialPageIfNeeded()
        }
        return model.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        model.onDownloadCompleted = onDownloadCompleted
    }
}

private struct IOSLoadErrorView: View {
    let message: String
    let failedURL: URL?
    let onRetry: () -> Void
    let onHome: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
                .foregroundStyle(.secondary)

            Text("ページを読み込めませんでした")
                .font(.title3.weight(.semibold))

            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let failedURL {
                Text(failedURL.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            HStack {
                Button("再読み込み", action: onRetry)
                    .buttonStyle(.borderedProminent)
                if let onHome {
                    Button("ホーム", action: onHome)
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding(24)
        .frame(maxWidth: 480)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .padding(24)
    }
}
