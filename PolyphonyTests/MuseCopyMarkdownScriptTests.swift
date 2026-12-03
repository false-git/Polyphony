import AppKit
import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class MuseCopyMarkdownScriptTests: XCTestCase {
    private let baseURL = URL(string: "https://muse.ai/")!

    private var fixtureHTML: String {
        """
        <!doctype html><html><body>
        <textarea id="composer"></textarea>
        <div data-hatch-assistant-message-body="true" id="body">
          <div class="prose">
            <h2 id="heading">Heading</h2>
            <p id="rich">Hello <strong>bold</strong>, <em>italic</em>, <code>inline code</code>, and <a href="https://example.com/a">link</a>.<br>Next line.</p>
            <ul id="bullets">
              <li>one</li>
              <li>two
                <ul>
                  <li>nested</li>
                  <li>nested two</li>
                </ul>
              </li>
            </ul>
            <ol id="numbers">
              <li>first</li>
              <li>second
                <ul><li>inner</li></ul>
              </li>
            </ol>
            <p id="partial">Alpha beta gamma delta.</p>
            <p id="code">Second paragraph <code>a`b</code>.</p>
            <button id="copyButton">Copy</button>
            <span aria-hidden="true">icon</span>
          </div>
        </div>
        <p id="outside">Outside message</p>
        <script>
          window.siteCopyCalls = 0;
          document.addEventListener('copy', function () {
            window.siteCopyCalls += 1;
          });
        </script>
        </body></html>
        """
    }

    private func makeWebView() async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: MuseCopyMarkdownScript.source,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        let webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 500, height: 400),
            configuration: configuration
        )
        webView.loadHTMLString(fixtureHTML, baseURL: baseURL)

        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            let value = try? await webView.evaluateJavaScript(
                "window.__polyphonyMuseCopyInstalled === true"
            )
            if (value as? Bool) == true {
                return webView
            }
        }
        XCTFail("User script was not installed")
        return webView
    }

    private func markdown(
        for webView: WKWebView,
        startID: String,
        startOffset: Int,
        endID: String,
        endOffset: Int
    ) async throws -> String? {
        try await webView.evaluateJavaScript(
            """
            var startEl = document.getElementById('\(startID)');
            var endEl = document.getElementById('\(endID)');
            var range = document.createRange();
            range.setStart(startEl.firstChild, \(startOffset));
            range.setEnd(endEl.firstChild, \(endOffset));
            var selection = window.getSelection();
            selection.removeAllRanges();
            selection.addRange(range);
            window.__polyphonyRangeToMarkdown(range);
            """
        ) as? String
    }

    func testConvertsWholeMessageBody() async throws {
        let webView = try await makeWebView()

        let result = try await webView.evaluateJavaScript(
            """
            var range = document.createRange();
            range.selectNodeContents(document.getElementById('body'));
            window.__polyphonyRangeToMarkdown(range);
            """
        ) as? String

        XCTAssertEqual(result, """
        ## Heading

        Hello **bold**, *italic*, `inline code`, and [link](https://example.com/a).
        Next line.

        - one
        - two
          - nested
          - nested two

        1. first
        2. second
          - inner

        Alpha beta gamma delta.

        Second paragraph ``a`b``.
        """)
    }

    func testConvertsOrderedListStartAttribute() async throws {
        let webView = try await makeWebView()

        let result = try await webView.evaluateJavaScript(
            """
            var host = document.createElement('div');
            host.innerHTML = '<ol start="3"><li>A</li><li>B</li></ol>';
            var range = document.createRange();
            range.selectNodeContents(host);
            window.__polyphonyRangeToMarkdown(range);
            """
        ) as? String

        XCTAssertEqual(result, "3. A\n4. B")
    }

    func testConvertsNestedListIndent() async throws {
        let webView = try await makeWebView()

        let result = try await webView.evaluateJavaScript(
            """
            var range = document.createRange();
            range.selectNodeContents(document.getElementById('bullets'));
            window.__polyphonyRangeToMarkdown(range);
            """
        ) as? String

        XCTAssertEqual(result, "- one\n- two\n  - nested\n  - nested two")
    }

    func testPartialSelectionWithinParagraph() async throws {
        let webView = try await makeWebView()

        let result = try await markdown(
            for: webView,
            startID: "partial",
            startOffset: 6,
            endID: "partial",
            endOffset: 17
        )

        XCTAssertEqual(result, "beta gamma")
    }

    func testPartialSelectionAcrossParagraphs() async throws {
        let webView = try await makeWebView()

        let result = try await webView.evaluateJavaScript(
            """
            var partial = document.getElementById('partial');
            var code = document.getElementById('code');
            var range = document.createRange();
            range.setStart(partial.firstChild, 6); // "beta gamma delta."
            range.setEnd(code.firstChild, 6);      // "Second"
            window.__polyphonyRangeToMarkdown(range);
            """
        ) as? String

        XCTAssertEqual(result, "beta gamma delta.\n\nSecond")
    }

    func testSkipsButtonsAndAriaHiddenIcons() async throws {
        let webView = try await makeWebView()

        let result = try await webView.evaluateJavaScript(
            """
            var rich = document.getElementById('rich');
            var range = document.createRange();
            range.setStartBefore(document.getElementById('copyButton'));
            range.setEndAfter(document.getElementById('copyButton').nextElementSibling);
            window.__polyphonyRangeToMarkdown(range);
            """
        ) as? String

        XCTAssertEqual(result, "")
    }

    func testMarkdownForSelectionRequiresMessageBody() async throws {
        let webView = try await makeWebView()

        let result = try await webView.evaluateJavaScript(
            """
            function selectRange(id) {
              var el = document.getElementById(id);
              var range = document.createRange();
              range.selectNodeContents(el);
              var selection = window.getSelection();
              selection.removeAllRanges();
              selection.addRange(range);
            }

            selectRange('body');
            var inside = window.__polyphonyMarkdownForSelection();

            selectRange('partial');
            var partial = window.__polyphonyMarkdownForSelection();

            selectRange('outside');
            var outside = window.__polyphonyMarkdownForSelection();

            var body = document.getElementById('body');
            var collapsed = document.createRange();
            collapsed.selectNodeContents(body);
            collapsed.collapse(true);
            var selection = window.getSelection();
            selection.removeAllRanges();
            selection.addRange(collapsed);
            var collapsedResult = window.__polyphonyMarkdownForSelection();

            ({ inside: inside, partial: partial, outside: outside, collapsed: collapsedResult })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["partial"] as? String, "Alpha beta gamma delta.")
        XCTAssertNotNil(result?["inside"] as? String)
        XCTAssertTrue(result?["outside"] is NSNull)
        XCTAssertTrue(result?["collapsed"] is NSNull)
    }

    func testSelectionStartingInBubblePaddingUsesNestedBody() async throws {
        let webView = try await makeWebView()

        let result = try await webView.evaluateJavaScript(
            """
            var bubble = document.createElement('div');
            bubble.className = 'hatch-chat-groupable-bubble';
            bubble.innerHTML = '<div data-hatch-assistant-message-body="true"><p>Hello <strong>world</strong></p></div>';
            document.body.appendChild(bubble);

            var body = bubble.querySelector('[data-hatch-assistant-message-body="true"]');
            var range = document.createRange();
            range.setStart(bubble, 0);
            range.setEnd(body.querySelector('strong').firstChild, 5);

            var selection = window.getSelection();
            selection.removeAllRanges();
            selection.addRange(range);
            window.__polyphonyMarkdownForSelection();
            """
        ) as? String

        XCTAssertEqual(result, "Hello **world**")
    }

    func testSyntheticCopyEventFallsBackToSiteHandler() async throws {
        let webView = try await makeWebView()

        let result = try await webView.evaluateJavaScript(
            """
            function copyAt(id) {
              var el = document.getElementById(id);
              var range = document.createRange();
              range.selectNodeContents(el);
              var selection = window.getSelection();
              selection.removeAllRanges();
              selection.addRange(range);

              var data = new DataTransfer();
              var event = new ClipboardEvent('copy', {
                clipboardData: data,
                bubbles: true,
                cancelable: true
              });
              el.dispatchEvent(event);
              return { text: data.getData('text/plain'), prevented: event.defaultPrevented };
            }

            window.siteCopyCalls = 0;
            var inside = copyAt('partial');
            var outside = copyAt('outside');
            ({ inside: inside, outside: outside, siteCopyCalls: window.siteCopyCalls })
            """
        ) as? [String: Any]

        let inside = result?["inside"] as? [String: Any]
        let outside = result?["outside"] as? [String: Any]
        XCTAssertEqual(inside?["text"] as? String, "")
        XCTAssertEqual(inside?["prevented"] as? Bool, false)
        XCTAssertEqual(outside?["text"] as? String, "")
        XCTAssertEqual(outside?["prevented"] as? Bool, false)
        XCTAssertEqual(result?["siteCopyCalls"] as? Int, 2)
    }
}
