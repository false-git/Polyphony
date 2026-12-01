import SwiftUI

struct BrowserLocationBar: View {
    @ObservedObject var model: WebViewModel

    @State private var text = ""
    @State private var inputError: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button {
                    model.goBack()
                } label: {
                    Image(systemName: "chevron.backward")
                }
                .disabled(!model.canGoBack)
                .help("戻る")
                .accessibilityLabel("戻る")

                Button {
                    model.goForward()
                } label: {
                    Image(systemName: "chevron.forward")
                }
                .disabled(!model.canGoForward)
                .help("進む")
                .accessibilityLabel("進む")

                Button {
                    model.reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("再読み込み")
                .accessibilityLabel("再読み込み")

                TextField("URL を入力", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($isFocused)
                    .onSubmit {
                        submit()
                    }
                    .accessibilityLabel("URL")
                    .accessibilityIdentifier("browserLocationField")

                if model.isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("読み込み中")
                }
            }

            if let inputError {
                Text(inputError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.leading, 84)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.bar)
        .onAppear {
            syncFromModel()
        }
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
