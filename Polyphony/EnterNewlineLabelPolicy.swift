import CoreGraphics

/// iOS タブバーの「Enterで改行」ラベル表示を決める。
/// iPhone 縦向き程度の狭い幅ではスイッチだけにし、iPad や横向きではラベルを残す。
enum EnterNewlineLabelPolicy {
    static let minimumWidthForLabel: CGFloat = 560

    static func shouldShowEnterNewlineLabel(width: CGFloat) -> Bool {
        width >= minimumWidthForLabel
    }
}
