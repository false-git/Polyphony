import Foundation
import os
import SwiftUI
import UIKit

private let iosDownloadLogger = Logger(
    subsystem: "net.wizard-limit.polyphony",
    category: "download"
)

struct IOSDownloadShareRequest: Identifiable {
    let id = UUID()
    let fileURL: URL
}

/// iOS のダウンロード完了を受け取り、共有シートで保存先を選んでもらう。
///
/// WebView は一時ディレクトリに保存するだけなので、共有シートの完了・
/// キャンセル後に一時ファイルを削除する。
@MainActor
final class IOSDownloadCoordinator: ObservableObject {
    @Published var request: IOSDownloadShareRequest?

    private var queue: [IOSDownloadShareRequest] = []
    private var presentedRequest: IOSDownloadShareRequest?
    private var isSheetActive = false

    func handle(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            queue.append(IOSDownloadShareRequest(fileURL: url))
            presentNextIfPossible()
        case .failure(let error):
            let nsError = error as NSError
            iosDownloadLogger.error(
                "ios failed domain=\(nsError.domain, privacy: .public) code=\(nsError.code)"
            )
        }
    }

    /// 共有シートの完了・キャンセル時に呼ぶ。一時ファイルを削除し、
    /// 続きのダウンロードがあれば次のシートを出せる状態にする。
    func complete(_ completedRequest: IOSDownloadShareRequest) {
        removeTemporaryFile(for: completedRequest)
        if presentedRequest?.id == completedRequest.id {
            presentedRequest = nil
        }
        if request?.id == completedRequest.id {
            request = nil
        }
    }

    /// `.sheet` が閉じた後に呼ぶ。完了ハンドラが来なかった場合も掃除する。
    func sheetDidDismiss() {
        if let presentedRequest {
            removeTemporaryFile(for: presentedRequest)
        }
        presentedRequest = nil
        request = nil
        isSheetActive = false
        presentNextIfPossible()
    }

    private func presentNextIfPossible() {
        guard !isSheetActive, request == nil, !queue.isEmpty else { return }
        let next = queue.removeFirst()
        presentedRequest = next
        isSheetActive = true
        request = next
    }

    private func removeTemporaryFile(for request: IOSDownloadShareRequest) {
        let directory = request.fileURL.deletingLastPathComponent()
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("PolyphonyDownloads", isDirectory: true)
            .standardizedFileURL.path

        guard directory.standardizedFileURL.path.hasPrefix(temporaryRoot + "/") else {
            iosDownloadLogger.error("ios cleanup skipped: unexpected path")
            return
        }

        try? FileManager.default.removeItem(at: directory)
    }
}

struct IOSActivityView: UIViewControllerRepresentable {
    let fileURL: URL
    let onComplete: @MainActor () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: [fileURL],
            applicationActivities: nil
        )
        controller.completionWithItemsHandler = { _, _, _, _ in
            onComplete()
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
