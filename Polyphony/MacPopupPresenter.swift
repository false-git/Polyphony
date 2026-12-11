import AppKit
import os
import WebKit

private let popupLogger = Logger(subsystem: "net.wizard-limit.polyphony", category: "popup")

/// アカウントタブのポップアップを macOS の別ウィンドウとして表示する。
@MainActor
final class MacPopupPresenter: NSObject, PopupPresenting {
    private var windows: [UUID: PopupWindow] = [:]

    private static let defaultSize = NSSize(width: 480, height: 720)
    private static let minimumSize = NSSize(width: 360, height: 480)
    private static let maximumSize = NSSize(width: 1200, height: 1000)

    func present(_ session: PopupWebSession) {
        let size = Self.windowSize(for: session.windowFeatures)
        let window = PopupWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.popupSession = session
        window.delegate = self
        window.minSize = Self.minimumSize
        window.title = session.displayTitle
        window.subtitle = session.hostDisplay ?? ""

        session.webView.frame = NSRect(origin: .zero, size: size)
        session.webView.autoresizingMask = [.width, .height]
        window.contentView = session.webView

        windows[session.id] = window
        session.onMetadataChange = { [weak self, weak session] in
            guard let self, let session else { return }
            self.updateChrome(for: session)
        }

        position(window, relativeTo: session)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()

        popupLogger.info(
            "window_open depth=\(session.depth) host=\(session.hostDisplay ?? "-", privacy: .public)"
        )
    }

    func dismiss(_ session: PopupWebSession) {
        session.onMetadataChange = nil
        guard let window = windows.removeValue(forKey: session.id) else { return }

        window.delegate = nil
        window.popupSession = nil
        window.contentView = nil
        if window.isVisible {
            window.close()
        }
    }

    func closeAll(reason: PopupCloseReason) {
        let sessions = windows.values.compactMap(\.popupSession)
        for session in sessions {
            session.close(reason: reason)
        }
    }

    private func updateChrome(for session: PopupWebSession) {
        guard let window = windows[session.id] else { return }
        window.title = session.displayTitle
        window.subtitle = session.hostDisplay ?? ""
    }

    private func position(_ window: NSWindow, relativeTo session: PopupWebSession) {
        // 配置の基準はポップアップ自身の webView ではなく、アカウントタブ
        // （または親ポップアップ）の webView。無ければキー／メインウィンドウ、
        // それも無ければ可視領域の中央に置く。
        let hostWindow = session.parentHostWebView?.window
        let parent = hostWindow ?? NSApp.keyWindow ?? NSApp.mainWindow
        let screen = parent?.screen ?? NSScreen.main ?? NSScreen.screens.first

        let frame = PopupWindowPlacement.initialFrame(
            parentFrame: parent?.frame,
            visibleFrame: screen?.visibleFrame,
            desiredSize: window.frame.size,
            minimumSize: Self.minimumSize
        )
        window.setFrame(frame, display: false)
    }

    private static func windowSize(for features: WKWindowFeatures) -> NSSize {
        let width = features.width?.doubleValue ?? defaultSize.width
        let height = features.height?.doubleValue ?? defaultSize.height
        return NSSize(
            width: min(max(width, minimumSize.width), maximumSize.width),
            height: min(max(height, minimumSize.height), maximumSize.height)
        )
    }
}

extension MacPopupPresenter: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? PopupWindow,
              let session = window.popupSession
        else {
            return
        }

        windows.removeValue(forKey: session.id)
        window.popupSession = nil
        session.close(reason: .user)
    }
}

/// Esc で閉じられるポップアップ用ウィンドウ。
private final class PopupWindow: NSWindow {
    weak var popupSession: PopupWebSession?

    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}
