import AppKit
import WebKit
import XCTest
@testable import Polyphony

@MainActor
final class MuseTextInputScriptTests: XCTestCase {
    private let baseURL = URL(string: "https://muse.ai/")!

    private func makeWebView(
        html: String,
        source: String = MuseTextInputScript.source,
        baseURL: URL? = nil
    ) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: source,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true
            )
        )
        let webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 400, height: 300),
            configuration: configuration
        )
        webView.loadHTMLString(html, baseURL: baseURL ?? self.baseURL)

        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            let value = try? await webView.evaluateJavaScript(
                "window.__polyphonyTextInputInstalled === true"
            )
            if (value as? Bool) == true {
                return webView
            }
        }
        XCTFail("User script was not installed")
        return webView
    }

    private var composerHTML: String {
        """
        <!doctype html><html><body>
        <form id="form" onsubmit="return false;">
          <textarea id="message"></textarea>
          <button id="send" type="submit" aria-label="Send">Send</button>
        </form>
        <input id="login" type="text" autocomplete="one-time-code">
        <script>
          window.clicks = 0;
          window.siteKeydowns = 0;
          window.loginKeydowns = 0;
          document.getElementById('send').addEventListener('click', function (event) {
            event.preventDefault();
            window.clicks += 1;
          });
          document.getElementById('message').addEventListener('keydown', function () {
            window.siteKeydowns += 1;
          });
          document.getElementById('login').addEventListener('keydown', function () {
            window.loginKeydowns += 1;
          });
        </script>
        </body></html>
        """
    }

    private var contentEditableHTML: String {
        """
        <!doctype html><html><body>
        <div id="composer">
          <div id="editor" contenteditable="true" role="textbox" aria-label="Message"></div>
          <div id="loginEditor" contenteditable="true" role="textbox" aria-label="Password"></div>
          <button id="send" aria-label="Send">Send</button>
        </div>
        <script>
          window.clicks = 0;
          window.siteKeydowns = 0;
          window.loginKeydowns = 0;
          document.getElementById('send').addEventListener('click', function (event) {
            event.preventDefault();
            window.clicks += 1;
          });
          document.getElementById('editor').addEventListener('keydown', function () {
            window.siteKeydowns += 1;
          });
          document.getElementById('loginEditor').addEventListener('keydown', function () {
            window.loginKeydowns += 1;
          });
        </script>
        </body></html>
        """
    }

    func testBrowserScriptAppliesOnNonMuseHost() async throws {
        let webView = try await makeWebView(
            html: composerHTML,
            source: MuseTextInputScript.browserSource,
            baseURL: URL(string: "https://example.com/")!
        )

        let result = try await webView.evaluateJavaScript(
            """
            var t = document.getElementById('message');
            t.value = '';
            window.clicks = 0;
            window.siteKeydowns = 0;
            var enter = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13,
              bubbles: true, cancelable: true
            });
            t.dispatchEvent(enter);
            var ctrlEnter = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13, ctrlKey: true,
              bubbles: true, cancelable: true
            });
            t.dispatchEvent(ctrlEnter);
            ({ value: t.value, clicks: window.clicks,
               siteKeydowns: window.siteKeydowns,
               enterPrevented: enter.defaultPrevented,
               ctrlEnterPrevented: ctrlEnter.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["value"] as? String, "\n")
        XCTAssertEqual(result?["clicks"] as? Int, 1)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 0)
        XCTAssertEqual(result?["enterPrevented"] as? Bool, true)
        XCTAssertEqual(result?["ctrlEnterPrevented"] as? Bool, true)
    }

    func testContentEditableEnterInsertsLineBreak() async throws {
        let webView = try await makeWebView(
            html: contentEditableHTML,
            source: MuseTextInputScript.browserSource,
            baseURL: URL(string: "https://example.com/")!
        )

        let result = try await webView.evaluateJavaScript(
            """
            var editor = document.getElementById('editor');
            editor.innerHTML = '';
            window.clicks = 0;
            window.siteKeydowns = 0;
            editor.focus();
            var range = document.createRange();
            range.selectNodeContents(editor);
            range.collapse(false);
            var selection = window.getSelection();
            selection.removeAllRanges();
            selection.addRange(range);
            var e = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13,
              bubbles: true, cancelable: true
            });
            editor.dispatchEvent(e);
            ({ html: editor.innerHTML, text: editor.innerText,
               clicks: window.clicks, siteKeydowns: window.siteKeydowns,
               prevented: e.defaultPrevented })
            """
        ) as? [String: Any]

        let html = result?["html"] as? String ?? ""
        let text = result?["text"] as? String ?? ""
        XCTAssertTrue(html.contains("<br") || text.contains("\n"), "html=\(html) text=\(text)")
        XCTAssertEqual(result?["clicks"] as? Int, 0)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 0)
        XCTAssertEqual(result?["prevented"] as? Bool, true)
    }

    func testContentEditableCtrlEnterClicksSendButton() async throws {
        let webView = try await makeWebView(
            html: contentEditableHTML,
            source: MuseTextInputScript.browserSource,
            baseURL: URL(string: "https://example.com/")!
        )

        let result = try await webView.evaluateJavaScript(
            """
            var editor = document.getElementById('editor');
            editor.innerHTML = '';
            window.clicks = 0;
            window.siteKeydowns = 0;
            editor.focus();
            var range = document.createRange();
            range.selectNodeContents(editor);
            range.collapse(false);
            var selection = window.getSelection();
            selection.removeAllRanges();
            selection.addRange(range);
            var e = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13, ctrlKey: true,
              bubbles: true, cancelable: true
            });
            editor.dispatchEvent(e);
            ({ html: editor.innerHTML, clicks: window.clicks,
               siteKeydowns: window.siteKeydowns, prevented: e.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["html"] as? String, "")
        XCTAssertEqual(result?["clicks"] as? Int, 1)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 0)
        XCTAssertEqual(result?["prevented"] as? Bool, true)
    }

    func testContentEditableToggleOffLeavesWebDefault() async throws {
        let webView = try await makeWebView(
            html: contentEditableHTML,
            source: MuseTextInputScript.browserSource,
            baseURL: URL(string: "https://example.com/")!
        )

        let result = try await webView.evaluateJavaScript(
            """
            window.__polyphonySetEnterNewlineEnabled(false);
            var editor = document.getElementById('editor');
            editor.innerHTML = '';
            window.clicks = 0;
            window.siteKeydowns = 0;
            editor.focus();
            var enter = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13,
              bubbles: true, cancelable: true
            });
            editor.dispatchEvent(enter);
            var ctrlEnter = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13, ctrlKey: true,
              bubbles: true, cancelable: true
            });
            editor.dispatchEvent(ctrlEnter);
            ({ html: editor.innerHTML, clicks: window.clicks,
               siteKeydowns: window.siteKeydowns,
               enterPrevented: enter.defaultPrevented,
               ctrlEnterPrevented: ctrlEnter.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["html"] as? String, "")
        XCTAssertEqual(result?["clicks"] as? Int, 0)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 2)
        XCTAssertEqual(result?["enterPrevented"] as? Bool, false)
        XCTAssertEqual(result?["ctrlEnterPrevented"] as? Bool, false)
    }

    func testContentEditableLoginFieldIsNotHandled() async throws {
        let webView = try await makeWebView(
            html: contentEditableHTML,
            source: MuseTextInputScript.browserSource,
            baseURL: URL(string: "https://example.com/")!
        )

        let result = try await webView.evaluateJavaScript(
            """
            var editor = document.getElementById('loginEditor');
            editor.innerHTML = '';
            window.clicks = 0;
            window.loginKeydowns = 0;
            editor.focus();
            var range = document.createRange();
            range.selectNodeContents(editor);
            range.collapse(false);
            var selection = window.getSelection();
            selection.removeAllRanges();
            selection.addRange(range);
            var e = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13,
              bubbles: true, cancelable: true
            });
            editor.dispatchEvent(e);
            ({ html: editor.innerHTML, clicks: window.clicks,
               loginKeydowns: window.loginKeydowns,
               prevented: e.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["html"] as? String, "")
        XCTAssertEqual(result?["clicks"] as? Int, 0)
        XCTAssertEqual(result?["loginKeydowns"] as? Int, 1)
        XCTAssertEqual(result?["prevented"] as? Bool, false)
    }

    func testPlainEnterInsertsNewlineAndDoesNotTriggerSiteHandler() async throws {
        let webView = try await makeWebView(html: composerHTML)

        let result = try await webView.evaluateJavaScript(
            """
            var t = document.getElementById('message');
            t.value = '';
            t.focus();
            var e = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13,
              bubbles: true, cancelable: true
            });
            t.dispatchEvent(e);
            ({ value: t.value, clicks: window.clicks,
               siteKeydowns: window.siteKeydowns, prevented: e.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["value"] as? String, "\n")
        XCTAssertEqual(result?["clicks"] as? Int, 0)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 0)
        XCTAssertEqual(result?["prevented"] as? Bool, true)
    }

    func testCtrlEnterClicksSendButtonOnlyOnce() async throws {
        let webView = try await makeWebView(html: composerHTML)

        let result = try await webView.evaluateJavaScript(
            """
            var t = document.getElementById('message');
            t.value = '';
            window.clicks = 0;
            window.siteKeydowns = 0;
            var first = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13, ctrlKey: true,
              bubbles: true, cancelable: true
            });
            t.dispatchEvent(first);
            var second = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13, ctrlKey: true,
              bubbles: true, cancelable: true
            });
            t.dispatchEvent(second);
            ({ value: t.value, clicks: window.clicks,
               siteKeydowns: window.siteKeydowns,
               prevented: first.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["value"] as? String, "")
        XCTAssertEqual(result?["clicks"] as? Int, 1)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 0)
        XCTAssertEqual(result?["prevented"] as? Bool, true)
    }

    func testIMECompositionDoesNothing() async throws {
        let webView = try await makeWebView(html: composerHTML)

        let result = try await webView.evaluateJavaScript(
            """
            var t = document.getElementById('message');
            t.value = '';
            window.clicks = 0;
            window.siteKeydowns = 0;
            var e = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13,
              bubbles: true, cancelable: true
            });
            Object.defineProperty(e, 'isComposing', { value: true });
            t.dispatchEvent(e);
            ({ value: t.value, clicks: window.clicks,
               siteKeydowns: window.siteKeydowns,
               prevented: e.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["value"] as? String, "")
        XCTAssertEqual(result?["clicks"] as? Int, 0)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 1)
        XCTAssertEqual(result?["prevented"] as? Bool, false)
    }

    func testKeyCode229DoesNothing() async throws {
        let webView = try await makeWebView(html: composerHTML)

        let result = try await webView.evaluateJavaScript(
            """
            var t = document.getElementById('message');
            t.value = '';
            window.clicks = 0;
            window.siteKeydowns = 0;
            var e = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 229,
              bubbles: true, cancelable: true
            });
            Object.defineProperty(e, 'keyCode', { value: 229 });
            t.dispatchEvent(e);
            ({ value: t.value, clicks: window.clicks,
               siteKeydowns: window.siteKeydowns,
               prevented: e.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["value"] as? String, "")
        XCTAssertEqual(result?["clicks"] as? Int, 0)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 1)
        XCTAssertEqual(result?["prevented"] as? Bool, false)
    }

    func testLoginInputIsNotHandled() async throws {
        let webView = try await makeWebView(html: composerHTML)

        let result = try await webView.evaluateJavaScript(
            """
            var input = document.getElementById('login');
            window.clicks = 0;
            window.loginKeydowns = 0;
            var e = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13,
              bubbles: true, cancelable: true
            });
            input.dispatchEvent(e);
            ({ clicks: window.clicks,
               loginKeydowns: window.loginKeydowns,
               prevented: e.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["clicks"] as? Int, 0)
        XCTAssertEqual(result?["loginKeydowns"] as? Int, 1)
        XCTAssertEqual(result?["prevented"] as? Bool, false)
    }

    func testSyntheticEnterFallbackWhenNoSendButtonExists() async throws {
        let html = """
        <!doctype html><html><body>
        <textarea id="message"></textarea>
        <script>
          window.siteKeydowns = 0;
          document.getElementById('message').addEventListener('keydown', function (event) {
            if (event.__polyphonySynthetic) window.siteKeydowns += 1;
          });
        </script>
        </body></html>
        """
        let webView = try await makeWebView(html: html)

        let result = try await webView.evaluateJavaScript(
            """
            var t = document.getElementById('message');
            t.value = '';
            window.siteKeydowns = 0;
            var e = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13, ctrlKey: true,
              bubbles: true, cancelable: true
            });
            t.dispatchEvent(e);
            ({ value: t.value, siteKeydowns: window.siteKeydowns })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["value"] as? String, "")
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 1)
    }

    func testDisabledEnterNewlineLeavesWebDefault() async throws {
        let webView = try await makeWebView(html: composerHTML)

        let result = try await webView.evaluateJavaScript(
            """
            window.__polyphonySetEnterNewlineEnabled(false);
            var t = document.getElementById('message');
            t.value = '';
            window.clicks = 0;
            window.siteKeydowns = 0;
            var enter = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13,
              bubbles: true, cancelable: true
            });
            t.dispatchEvent(enter);
            var ctrlEnter = new KeyboardEvent('keydown', {
              key: 'Enter', code: 'Enter', keyCode: 13, ctrlKey: true,
              bubbles: true, cancelable: true
            });
            t.dispatchEvent(ctrlEnter);
            ({ value: t.value, clicks: window.clicks,
               siteKeydowns: window.siteKeydowns,
               enterPrevented: enter.defaultPrevented,
               ctrlEnterPrevented: ctrlEnter.defaultPrevented })
            """
        ) as? [String: Any]

        XCTAssertEqual(result?["value"] as? String, "")
        XCTAssertEqual(result?["clicks"] as? Int, 0)
        XCTAssertEqual(result?["siteKeydowns"] as? Int, 2)
        XCTAssertEqual(result?["enterPrevented"] as? Bool, false)
        XCTAssertEqual(result?["ctrlEnterPrevented"] as? Bool, false)
    }
}
