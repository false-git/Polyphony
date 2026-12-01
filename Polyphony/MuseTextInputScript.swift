import Foundation

enum MuseTextInputScript {
    /// Muse アカウントタブ用。Muse のホストとログイン画面だけに適用する。
    static let source = template.replacingOccurrences(
        of: "__RESTRICT_TO_MUSE_HOSTS__",
        with: "true"
    )

    /// 通常のブラウザタブ用。ホストを問わず textarea に適用する。
    /// ログイン入力欄と認証パスは除外する。
    static let browserSource = template.replacingOccurrences(
        of: "__RESTRICT_TO_MUSE_HOSTS__",
        with: "false"
    )

    private static let template = """
    (() => {
      if (window.__polyphonyTextInputInstalled) return;
      window.__polyphonyTextInputInstalled = true;
      window.__polyphonySetEnterNewlineEnabled = function (enabled) {
        window.__polyphonyEnterNewlineEnabled = !!enabled;
      };

      const restrictToMuseHosts = __RESTRICT_TO_MUSE_HOSTS__;
      const host = (location.hostname || '').toLowerCase();
      if (restrictToMuseHosts) {
        if (!(host === 'muse.ai' || host.endsWith('.muse.ai'))) return;
        if (host.startsWith('auth.') || host.includes('.auth.')) return;
      }
      if (/(^|\\/)(login|signin|auth|oauth|logout)(\\/|$)/i.test(location.pathname || '')) return;

      const isTextarea = (el) => el instanceof HTMLTextAreaElement;

      const isLoginField = (el) => {
        if (el.getAttribute('autocomplete') === 'one-time-code') return true;
        const form = el.closest('form');
        return !!form && /login|signin|auth/i.test(form.getAttribute('action') || '');
      };

      const sendButtonFor = (el) => {
        const form = el.closest('form');
        if (form) {
          const submit = form.querySelector('button[type="submit"], input[type="submit"]');
          if (submit) return submit;
          const labelled = form.querySelector(
            'button[aria-label*="send" i], button[title*="send" i],' +
            'button[aria-label*="送信"], button[title*="送信"]'
          );
          if (labelled) return labelled;
        }

        let node = el.parentElement;
        for (let depth = 0; node && depth < 5; depth += 1, node = node.parentElement) {
          const button = node.querySelector(
            'button[aria-label*="send" i], button[title*="send" i],' +
            'button[data-testid*="send" i],' +
            'button[aria-label*="送信"], button[title*="送信"]'
          );
          if (button) return button;
        }
        return null;
      };

      let sending = false;

      const send = (el) => {
        if (sending) return;
        sending = true;

        const button = sendButtonFor(el);
        if (button) {
          button.click();
        } else {
          const event = new KeyboardEvent('keydown', {
            key: 'Enter',
            code: 'Enter',
            keyCode: 13,
            which: 13,
            bubbles: true,
            cancelable: true
          });
          Object.defineProperty(event, '__polyphonySynthetic', { value: true });
          el.dispatchEvent(event);
        }

        setTimeout(() => { sending = false; }, 600);
      };

      const insertNewline = (el) => {
        const start = el.selectionStart ?? el.value.length;
        const end = el.selectionEnd ?? start;
        el.setRangeText('\\n', start, end, 'end');
        el.dispatchEvent(new Event('input', { bubbles: true }));
      };

      document.addEventListener('keydown', (event) => {
        if (event.isComposing || event.keyCode === 229) return;
        if (event.__polyphonySynthetic) return;
        if (window.__polyphonyEnterNewlineEnabled === false) return;

        const el = event.target;
        if (!isTextarea(el) || el.disabled || el.readOnly) return;
        if (isLoginField(el)) return;
        if (event.key !== 'Enter' && event.code !== 'Enter') return;

        if (event.ctrlKey && !event.metaKey && !event.altKey) {
          event.preventDefault();
          event.stopImmediatePropagation();
          send(el);
          return;
        }

        if (event.ctrlKey || event.metaKey || event.altKey) return;

        event.preventDefault();
        event.stopImmediatePropagation();
        insertNewline(el);
      }, true);
    })();
    """
}
