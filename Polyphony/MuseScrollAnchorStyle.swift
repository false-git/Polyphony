import Foundation

/// Muse チャットのタイムラインで、仮想リストの行入れ替え時に
/// WebKit の scroll anchoring がスクロール位置を補正して上へ戻る問題を抑止する。
///
/// 対象は実測で特定したタイムラインのスクロールコンテナだけにする。
/// `*` や `!important` は使わない。
enum MuseScrollAnchorStyle {
    /// 実測（2026-12-14）で特定した、チャットのタイムラインのスクロールコンテナ。
    /// `overflowY=auto`、`scrollHeight=6459` / `clientHeight=857`。ページ内で一意。
    static let selector = "#hatch-chat-scroll"

    static let css = "\(selector) { overflow-anchor: none; }"

    /// 二重注入を防ぐためのマーカー。
    static let styleElementID = "polyphony-scroll-anchor-style"

    static let source = """
    (() => {
      if (document.getElementById('\(styleElementID)')) return;
      const style = document.createElement('style');
      style.id = '\(styleElementID)';
      style.textContent = `\(css)`;
      document.documentElement.appendChild(style);
    })();
    """
}
