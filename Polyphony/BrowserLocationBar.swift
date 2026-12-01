import SwiftUI

struct BrowserLocationBar: View {
    @ObservedObject var model: WebViewModel
    let onAddTab: () -> Void

    @State private var text = ""
    @State private var inputError: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                WebNavigationButtons(model: model, showsHome: false)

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

                Button(action: onAddTab) {
                    Image(systemName: "plus")
                }
                .help("新しいブラウザタブ")
                .accessibilityLabel("新しいブラウザタブ")
                .accessibilityIdentifier("browserLocationAddTab")
            }
            .padding(.horizontal, 10)
            .frame(height: WebControlBarMetrics.height)

            if let inputError {
                Text(inputError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
            }
        }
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
