import CoreGraphics

/// ポップアップの初期フレームを決める純粋関数。
///
/// 親ウィンドウの中央を基準にし、`visibleFrame`（メニューバー・Dock を除いた
/// 可視領域）からはみ出す場合は原点を補正する。可視領域より大きい場合は
/// サイズを可視領域まで縮める。
enum PopupWindowPlacement {
    static func initialFrame(
        parentFrame: CGRect?,
        visibleFrame: CGRect?,
        desiredSize: CGSize,
        minimumSize: CGSize
    ) -> CGRect {
        guard let visibleFrame else {
            return unclampedFrame(
                parentFrame: parentFrame,
                desiredSize: desiredSize,
                minimumSize: minimumSize
            )
        }

        // 可視領域を上限、minimumSize を下限にする。可視領域自体が
        // minimumSize より小さい場合は、画面内に収めることを優先する。
        let size = CGSize(
            width: min(max(desiredSize.width, minimumSize.width), visibleFrame.width),
            height: min(max(desiredSize.height, minimumSize.height), visibleFrame.height)
        )

        let center = parentFrame.map { CGPoint(x: $0.midX, y: $0.midY) }
            ?? CGPoint(x: visibleFrame.midX, y: visibleFrame.midY)
        let proposedOrigin = CGPoint(
            x: center.x - size.width / 2,
            y: center.y - size.height / 2
        )

        return CGRect(
            origin: CGPoint(
                x: min(
                    max(proposedOrigin.x, visibleFrame.minX),
                    visibleFrame.maxX - size.width
                ),
                y: min(
                    max(proposedOrigin.y, visibleFrame.minY),
                    visibleFrame.maxY - size.height
                )
            ),
            size: size
        )
    }

    private static func unclampedFrame(
        parentFrame: CGRect?,
        desiredSize: CGSize,
        minimumSize: CGSize
    ) -> CGRect {
        let size = CGSize(
            width: max(desiredSize.width, minimumSize.width),
            height: max(desiredSize.height, minimumSize.height)
        )
        let origin = parentFrame.map {
            CGPoint(x: $0.midX - size.width / 2, y: $0.midY - size.height / 2)
        } ?? .zero
        return CGRect(origin: origin, size: size)
    }
}
