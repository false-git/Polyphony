import XCTest
@testable import Polyphony

final class FileOpenPanelPolicyTests: XCTestCase {
    func testDefaultRequestAllowsSingleFileOnly() {
        let settings = FileOpenPanelPolicy.macSettings(for: FileOpenPanelRequest())

        XCTAssertTrue(settings.canChooseFiles)
        XCTAssertFalse(settings.canChooseDirectories)
        XCTAssertFalse(settings.allowsMultipleSelection)
    }

    func testMultipleSelectionIsPropagated() {
        let request = FileOpenPanelRequest(allowsMultipleSelection: true)
        let settings = FileOpenPanelPolicy.macSettings(for: request)

        XCTAssertTrue(settings.canChooseFiles)
        XCTAssertFalse(settings.canChooseDirectories)
        XCTAssertTrue(settings.allowsMultipleSelection)
    }

    func testDirectoryRequestChoosesDirectoriesOnly() {
        let request = FileOpenPanelRequest(allowsDirectories: true)
        let settings = FileOpenPanelPolicy.macSettings(for: request)

        XCTAssertFalse(settings.canChooseFiles)
        XCTAssertTrue(settings.canChooseDirectories)
        XCTAssertFalse(settings.allowsMultipleSelection)
    }

    func testDirectoryRequestKeepsMultipleSelection() {
        let request = FileOpenPanelRequest(
            allowsMultipleSelection: true,
            allowsDirectories: true
        )
        let settings = FileOpenPanelPolicy.macSettings(for: request)

        XCTAssertFalse(settings.canChooseFiles)
        XCTAssertTrue(settings.canChooseDirectories)
        XCTAssertTrue(settings.allowsMultipleSelection)
    }
}
