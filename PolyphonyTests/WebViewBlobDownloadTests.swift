#if os(macOS)
import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class WebViewBlobDownloadTests: XCTestCase {
    func testBlobAnchorDownloadIsSavedToProvidedDirectory() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PolyphonyBlobDownloadTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // 実測時の Muse の HTML と同じ約 1,163,656 バイトにする。
        let prefix = "<!doctype html><html><body>"
        let line = "<p>Polyphony ダウンロード確認</p>\n"
        let targetBytes = 1_163_656
        let repeatCount = max(
            1,
            (targetBytes - prefix.utf8.count - "</body></html>".utf8.count) / line.utf8.count
        )
        let content = prefix + String(repeating: line, count: repeatCount) + "</body></html>"
        let filename = "mugi-osanpo-diary-2026-12-05-kawagoe.html"
        let base64 = Data(content.utf8).base64EncodedString()

        let html = """
        <!doctype html><html><body>
        <script>
        window.__polyphonyStartDownload = function () {
          const binary = atob('\(base64)');
          const bytes = Uint8Array.from(binary, (c) => c.charCodeAt(0));
          const blob = new Blob([bytes], { type: 'text/html;charset=utf-8' });
          const url = URL.createObjectURL(blob);
          const a = document.createElement('a');
          a.href = url;
          a.download = '\(filename)';
          document.body.appendChild(a);
          a.click();
          a.remove();
          URL.revokeObjectURL(url);
        };
        </script>
        </body></html>
        """

        let model = WebViewModel(
            dataStore: .nonPersistent(),
            mode: .museAccount,
            downloadsDirectory: directory
        )

        let completed = expectation(description: "download completed")
        var result: Result<URL, Error>?
        model.onDownloadCompleted = { downloadResult in
            result = downloadResult
            completed.fulfill()
        }

        model.webView.loadHTMLString(html, baseURL: URL(string: "https://muse.ai/")!)

        var isReady = false
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            let value = try? await model.webView.evaluateJavaScript(
                "typeof window.__polyphonyStartDownload === 'function'"
            )
            if (value as? Bool) == true {
                isReady = true
                break
            }
        }
        XCTAssertTrue(isReady, "The fixture page did not finish loading")

        try await model.webView.evaluateJavaScript("window.__polyphonyStartDownload()")
        await fulfillment(of: [completed], timeout: 20)

        let savedURL = try XCTUnwrap(try result?.get())
        XCTAssertEqual(
            savedURL.deletingLastPathComponent().standardizedFileURL.path,
            directory.standardizedFileURL.path
        )
        XCTAssertEqual(savedURL.lastPathComponent, filename)
        XCTAssertEqual(try Data(contentsOf: savedURL).count, content.utf8.count)
        XCTAssertEqual(try String(contentsOf: savedURL, encoding: .utf8), content)
    }
}
#endif
