import XCTest
@testable import Polyphony

final class MuseVideoPosterStyleTests: XCTestCase {
    func testSelectorTargetsOnlyInlineChatVideoPoster() {
        XCTAssertTrue(
            MuseVideoPosterStyle.selector.contains(
                #"[data-testid="hatch-chat-attachment-presentation-video"]"#
            )
        )
        XCTAssertTrue(
            MuseVideoPosterStyle.selector.contains(
                #"[data-hatch-video-wrapper="true"] > img[aria-hidden="true"]"#
            )
        )
        XCTAssertTrue(MuseVideoPosterStyle.css.contains("display: none !important"))
        XCTAssertTrue(MuseVideoPosterStyle.source.contains("polyphony-muse-video-poster-style"))
    }
}
