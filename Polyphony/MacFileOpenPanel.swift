import AppKit
import WebKit

/// macOS のファイル選択を `NSOpenPanel` のシートとして表示する。
@MainActor
final class MacFileOpenPanelPresenter: FileOpenPanelPresenting {
    private var activePanel: NSOpenPanel?

    func present(
        _ request: FileOpenPanelRequest,
        from webView: WKWebView,
        completion: @escaping @MainActor (FileOpenPanelResult) -> Void
    ) {
        let settings = FileOpenPanelPolicy.macSettings(for: request)
        let parentWindow = webView.window
            ?? NSApp.keyWindow
            ?? NSApp.mainWindow

        guard let parentWindow else {
            completion(.failed(.noWindow))
            return
        }

        let panel = NSOpenPanel()
        panel.canChooseFiles = settings.canChooseFiles
        panel.canChooseDirectories = settings.canChooseDirectories
        panel.allowsMultipleSelection = settings.allowsMultipleSelection
        panel.canCreateDirectories = false
        panel.resolvesAliases = true
        activePanel = panel

        panel.beginSheetModal(for: parentWindow) { [weak self] response in
            self?.activePanel = nil

            guard response == .OK else {
                completion(.cancelled)
                return
            }

            let urls = panel.urls
            completion(urls.isEmpty ? .cancelled : .selected(urls))
        }
    }
}
