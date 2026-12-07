import XCTest
@testable import Polyphony

final class DownloadDestinationTests: XCTestCase {
    private var directory = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PolyphonyDownloadTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testEmptySuggestedFilenameFallsBack() {
        XCTAssertEqual(DownloadDestination.sanitizedFilename(""), "download.html")
        XCTAssertEqual(DownloadDestination.sanitizedFilename("   \n\t"), "download.html")
        XCTAssertEqual(DownloadDestination.sanitizedFilename("\u{0}\u{1}"), "download.html")
        XCTAssertEqual(DownloadDestination.sanitizedFilename(" . "), "download.html")
    }

    func testMuseSuggestedFilenameIsKept() {
        XCTAssertEqual(
            DownloadDestination.sanitizedFilename(
                "mugi-osanpo-diary-2026-12-05-kawagoe.html"
            ),
            "mugi-osanpo-diary-2026-12-05-kawagoe.html"
        )
    }

    func testPathSeparatorsAndControlCharactersAreSanitized() {
        XCTAssertEqual(
            DownloadDestination.sanitizedFilename("a/b\\c:d.html"),
            "a_b_c_d.html"
        )
        XCTAssertEqual(
            DownloadDestination.sanitizedFilename("../evil/name\r\n.html"),
            "_evil_name.html"
        )
        XCTAssertEqual(
            DownloadDestination.sanitizedFilename("..hidden.html.."),
            "hidden.html"
        )
    }

    func testLongFilenameKeepsExtensionAndFitsLimit() {
        let name = String(repeating: "a", count: 300) + ".html"
        let sanitized = DownloadDestination.sanitizedFilename(name)
        XCTAssertLessThanOrEqual(sanitized.utf8.count, 200)
        XCTAssertTrue(sanitized.hasSuffix(".html"))
        XCTAssertFalse(sanitized.isEmpty)
    }

    func testUniqueFileURLAddsIncrementingSuffix() throws {
        try Data().write(to: directory.appendingPathComponent("diary.html"))
        try Data().write(to: directory.appendingPathComponent("diary-1.html"))

        let url = DownloadDestination.uniqueFileURL(
            in: directory,
            filename: "diary.html"
        )

        XCTAssertEqual(url.lastPathComponent, "diary-2.html")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testUniqueFileURLRespectsReservedPaths() {
        let reserved = directory
            .appendingPathComponent("diary.html")
            .path
        let reserved1 = directory
            .appendingPathComponent("diary-1.html")
            .path

        let url = DownloadDestination.uniqueFileURL(
            in: directory,
            filename: "diary.html",
            reservedPaths: [reserved, reserved1]
        )

        XCTAssertEqual(url.lastPathComponent, "diary-2.html")
    }

    func testUniqueFileURLWithoutExtension() throws {
        try Data().write(to: directory.appendingPathComponent("notes"))

        let url = DownloadDestination.uniqueFileURL(
            in: directory,
            filename: "notes"
        )

        XCTAssertEqual(url.lastPathComponent, "notes-1")
    }
}
