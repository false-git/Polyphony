import SwiftUI

enum WebControlBarMetrics {
    static let height: CGFloat = 36
}

/// アカウントタブとブラウザタブで共通のナビゲーション部分。
struct WebNavigationButtons: View {
    @ObservedObject var model: WebViewModel
    let showsHome: Bool

    var body: some View {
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

            if showsHome {
                Button {
                    model.loadHome()
                } label: {
                    Image(systemName: "house")
                }
                .help("ホーム")
                .accessibilityLabel("ホーム")
            }
        }
    }
}

/// アカウントタブ上部の操作バー。ウィンドウツールバーを使わず、
/// ブラウザタブのロケーションバーと同じ高さに揃える。
struct AccountControlBar: View {
    @ObservedObject var model: WebViewModel

    var body: some View {
        HStack(spacing: 6) {
            WebNavigationButtons(model: model, showsHome: true)
            Spacer()

            if model.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("読み込み中")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: WebControlBarMetrics.height)
        .background(.bar)
    }
}
