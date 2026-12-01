import AppKit
import SwiftUI

/// ウィンドウのフレーム自動保存と、画面外フレームの補正を行う。
struct WindowFrameAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        WindowFrameView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class WindowFrameView: NSView {
    private static let autosaveName = NSWindow.FrameAutosaveName("Polyphony.MainWindow")
    private var didConfigure = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        guard !didConfigure, let window else { return }
        didConfigure = true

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
}
