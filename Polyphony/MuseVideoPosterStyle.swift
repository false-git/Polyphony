import Foundation

/// Muse のインライン動画に重なる黒い poster `<img>` を隠す。
///
/// Muse はインライン動画の再生中以外に `posterSrc` の `<img>` を
/// 動画の上へ重ねる。この画像が黒いため、ホバー解除後に最終フレームが
/// 隠れてしまう。動画要素の直後の poster 画像だけを対象にする。
enum MuseVideoPosterStyle {
    static let selector = #"[data-testid="hatch-chat-attachment-presentation-video"] [data-hatch-video-wrapper="true"] > img[aria-hidden="true"]"#

    static let css = "\(selector) { display: none !important; }"

    static let source = """
    (() => {
      if (document.getElementById('polyphony-muse-video-poster-style')) return;
      const style = document.createElement('style');
      style.id = 'polyphony-muse-video-poster-style';
      style.textContent = `\(css)`;
      (document.head || document.documentElement).appendChild(style);
    })();
    """
}
