import XCTest
@testable import Polyphony

final class MuseScrollAnchorStyleTests: XCTestCase {
    func testSelectorIsOnlyTheChatTimelineID() {
        XCTAssertEqual(MuseScrollAnchorStyle.selector, "#hatch-chat-scroll")
        XCTAssertTrue(MuseScrollAnchorStyle.selector.hasPrefix("#"))
        XCTAssertFalse(MuseScrollAnchorStyle.selector.contains(","))
        XCTAssertFalse(MuseScrollAnchorStyle.selector.contains(" "))
    }

    func testCSSDisablesAnchoringWithoutGlobalSelectorOrImportant() {
        XCTAssertEqual(
            MuseScrollAnchorStyle.css,
            "#hatch-chat-scroll { overflow-anchor: none; }"
        )
        XCTAssertTrue(MuseScrollAnchorStyle.css.contains("overflow-anchor: none"))
        XCTAssertFalse(MuseScrollAnchorStyle.css.contains("*"))
        XCTAssertFalse(MuseScrollAnchorStyle.css.contains("!important"))
    }

    func testSourceInjectsStyleOnceAndUsesDocumentElement() {
        XCTAssertTrue(
            MuseScrollAnchorStyle.source.contains(
                "document.getElementById('\(MuseScrollAnchorStyle.styleElementID)')"
            )
        )
        XCTAssertTrue(MuseScrollAnchorStyle.source.contains("document.documentElement.appendChild(style)"))
        XCTAssertTrue(MuseScrollAnchorStyle.source.contains("style.textContent = `\(MuseScrollAnchorStyle.css)`"))
        XCTAssertFalse(MuseScrollAnchorStyle.source.contains("*"))
        XCTAssertFalse(MuseScrollAnchorStyle.source.contains("!important"))

        let markerCount = MuseScrollAnchorStyle.source
            .components(separatedBy: MuseScrollAnchorStyle.styleElementID)
            .count - 1
        XCTAssertEqual(markerCount, 2)
    }
}
