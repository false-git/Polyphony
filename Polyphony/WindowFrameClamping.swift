import AppKit

enum WindowFrameClamping {
    /// 画面外や過大なウィンドウ枠を、可視領域に収まる位置・サイズへ補正する。
    static func clampedFrame(
        _ frame: NSRect,
        visibleFrames: [NSRect]
    ) -> NSRect {
        guard !visibleFrames.isEmpty else { return frame }

        if visibleFrames.contains(where: { $0.contains(frame) }) {
            return frame
        }

        let target = visibleFrames.max { lhs, rhs in
            area(lhs.intersection(frame)) < area(rhs.intersection(frame))
        } ?? visibleFrames[0]

        var result = frame
        result.size.width = min(frame.width, target.width)
        result.size.height = min(frame.height, target.height)
        result.origin.x = target.midX - result.width / 2
        result.origin.y = target.midY - result.height / 2
        result.origin.x = min(max(result.origin.x, target.minX), target.maxX - result.width)
        result.origin.y = min(max(result.origin.y, target.minY), target.maxY - result.height)

        return result
    }

    private static func area(_ rect: NSRect) -> CGFloat {
        rect.isNull ? 0 : rect.width * rect.height
    }
}
