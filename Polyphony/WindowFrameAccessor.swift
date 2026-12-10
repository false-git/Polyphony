import AppKit
import SwiftUI

/// ウィンドウのフレーム自動保存と、画面外フレームの補正を行う。
struct WindowFrameAccessor: NSViewRepresentable {
    var onWindowClose: (() -> Void)?

    func makeNSView(context: Context) -> NSView {
        let view = WindowFrameView()
        view.onWindowClose = onWindowClose
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class WindowFrameView: NSView {
    private static let autosaveName = NSWindow.FrameAutosaveName("Polyphony.MainWindow")
    private var didConfigure = false
    private var closeObserver: NSObjectProtocol?
    var onWindowClose: (() -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        guard !didConfigure, let window else { return }
        didConfigure = true

        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onWindowClose?()
            }
        }

        DispatchQueue.main.async { [weak window] in
            guard let window else { return }
            window.setFrameAutosaveName(Self.autosaveName)
            _ = window.setFrameUsingName(Self.autosaveName)

            let visibleFrames = NSScreen.screens.map(\.visibleFrame)
            let clamped = WindowFrameClamping.clampedFrame(
                window.frame,
                visibleFrames: visibleFrames
            )
            if clamped != window.frame {
                window.setFrame(clamped, display: true)
            }
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)

        if newWindow == nil, let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }
    }
}
