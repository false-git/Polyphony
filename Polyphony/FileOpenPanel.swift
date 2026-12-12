import Foundation
import os
import WebKit

private let filePanelLogger = Logger(
    subsystem: "net.wizard-limit.polyphony",
    category: "filepanel"
)

/// ファイル選択を要求した画面。ログの区別にだけ使う。
enum FileOpenPanelSurface: String, Sendable {
    case account
    case browser
    case popup
}

/// `WKOpenPanelParameters` のうち、Polyphony が扱う設定だけを持つ値型。
struct FileOpenPanelRequest: Equatable, Sendable {
    let allowsMultipleSelection: Bool
    let allowsDirectories: Bool

    init(
        allowsMultipleSelection: Bool = false,
        allowsDirectories: Bool = false
    ) {
        self.allowsMultipleSelection = allowsMultipleSelection
        self.allowsDirectories = allowsDirectories
    }

    @MainActor
    init(parameters: WKOpenPanelParameters) {
        self.init(
            allowsMultipleSelection: parameters.allowsMultipleSelection,
            allowsDirectories: parameters.allowsDirectories
        )
    }
}

/// macOS の `NSOpenPanel` に渡す設定。
struct MacFileOpenPanelSettings: Equatable, Sendable {
    let canChooseFiles: Bool
    let canChooseDirectories: Bool
    let allowsMultipleSelection: Bool
}

enum FileOpenPanelPolicy {
    static func macSettings(
        for request: FileOpenPanelRequest
    ) -> MacFileOpenPanelSettings {
        MacFileOpenPanelSettings(
            canChooseFiles: !request.allowsDirectories,
            canChooseDirectories: request.allowsDirectories,
            allowsMultipleSelection: request.allowsMultipleSelection
        )
    }

}

enum FileOpenPanelFailure: String, Equatable, Sendable {
    case noWindow = "no_window"
    case noPresenter = "no_presenter"
}

/// プレゼンタからコーディネータへ返す結果。
/// 完了ハンドラに渡す URL と、ログに残す失敗理由を分けて扱う。
enum FileOpenPanelResult: Equatable, Sendable {
    case selected([URL])
    case cancelled
    case failed(FileOpenPanelFailure)
}

@MainActor
protocol FileOpenPanelPresenting: AnyObject {
    func present(
        _ request: FileOpenPanelRequest,
        from webView: WKWebView,
        completion: @escaping @MainActor (FileOpenPanelResult) -> Void
    )
}

/// アプリ全体で 1 つのファイル選択パネルだけを表示する。
/// パネル表示中の再入はキャンセル扱いにし、完了ハンドラを必ず 1 回だけ呼ぶ。
@MainActor
final class FileOpenPanelCoordinator {
    #if os(macOS)
    static let shared = FileOpenPanelCoordinator(
        presenter: MacFileOpenPanelPresenter()
    )
    #endif

    private let presenter: (any FileOpenPanelPresenting)?
    private var activeRequest: FileOpenPanelRequest?
    private var activeCompletion: (@MainActor ([URL]?) -> Void)?
    private var activeID: UUID?

    init(presenter: (any FileOpenPanelPresenting)?) {
        self.presenter = presenter
    }

    func present(
        request: FileOpenPanelRequest,
        from webView: WKWebView,
        surface: FileOpenPanelSurface,
        completion: @escaping @MainActor ([URL]?) -> Void
    ) {
        guard activeID == nil else {
            filePanelLogger.info(
                "filepanel_busy surface=\(surface.rawValue, privacy: .public)"
            )
            completion(nil)
            return
        }

        guard let presenter else {
            filePanelLogger.info(
                "filepanel_fail reason=no_presenter surface=\(surface.rawValue, privacy: .public)"
            )
            completion(nil)
            return
        }

        let id = UUID()
        activeID = id
        activeRequest = request
        activeCompletion = completion

        filePanelLogger.info(
            "filepanel_open platform=\(Self.platformName, privacy: .public) surface=\(surface.rawValue, privacy: .public) multiple=\(request.allowsMultipleSelection, privacy: .public) directories=\(request.allowsDirectories, privacy: .public)"
        )

        presenter.present(request, from: webView) { [weak self] result in
            self?.finish(id: id, result: result)
        }
    }

    private func finish(id: UUID, result: FileOpenPanelResult) {
        guard activeID == id else { return }

        let request = activeRequest
        let completion = activeCompletion
        activeID = nil
        activeRequest = nil
        activeCompletion = nil

        switch result {
        case .selected(let urls) where !urls.isEmpty:
            let kind = request?.allowsDirectories == true ? "directories" : "files"
            filePanelLogger.info(
                "filepanel_complete count=\(urls.count, privacy: .public) kind=\(kind, privacy: .public)"
            )
            completion?(urls)
        case .selected, .cancelled:
            filePanelLogger.info("filepanel_cancel")
            completion?(nil)
        case .failed(let failure):
            filePanelLogger.info(
                "filepanel_fail reason=\(failure.rawValue, privacy: .public)"
            )
            completion?(nil)
        }
    }

    private static var platformName: String {
        #if os(macOS)
        "macos"
        #elseif os(iOS)
        "ios"
        #endif
    }
}
