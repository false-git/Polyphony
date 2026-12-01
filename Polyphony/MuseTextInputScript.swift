import Foundation

enum MuseTextInputScript {
    /// Muse アカウントタブ用。Muse のホストとログイン画面だけに適用する。
    static let source = template.replacingOccurrences(
        of: "__RESTRICT_TO_MUSE_HOSTS__",
        with: "true"
    )

    /// 通常のブラウザタブ用。ホストを問わず textarea / contenteditable に適用する。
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

      const isLoginField = (el) => {
        if (el.getAttribute('autocomplete') === 'one-time-code') return true;
        if (el.closest(
          '[autocomplete="one-time-code"],' +
          '[autocomplete="current-password"],' +
          '[autocomplete="new-password"]'
        )) return true;

        const form = el.closest('form');
        if (form && /login|signin|auth/i.test(form.getAttribute('action') || '')) return true;

        const label = [
          el.getAttribute('aria-label'),
          el.getAttribute('aria-placeholder'),
          el.getAttribute('placeholder'),
          el.getAttribute('data-placeholder')
        ].filter(Boolean).join(' ').toLowerCase();

        return /(password|passcode|one-time|login|sign-in|signin|authentication|パスワード|認証|ログイン)/.test(label);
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

      const insertTextareaNewline = (el) => {
        const start = el.selectionStart ?? el.value.length;
        const end = el.selectionEnd ?? start;
        el.setRangeText('\\n', start, end, 'end');
        el.dispatchEvent(new Event('input', { bubbles: true }));
      };

      const insertContentEditableNewline = (el) => {
        el.focus();

        let selection = window.getSelection();
        if (!selection || selection.rangeCount === 0 || !el.contains(selection.anchorNode)) {
          const range = document.createRange();
          range.selectNodeContents(el);
          range.collapse(false);
          selection = window.getSelection();
          if (!selection) return;
          selection.removeAllRanges();
          selection.addRange(range);
        }

        const before = el.innerHTML;
        try {
          document.execCommand('insertLineBreak', false, null);
        } catch (e) {}
        if (el.innerHTML !== before) return;

        selection = window.getSelection();
        if (!selection || selection.rangeCount === 0) return;

        const range = selection.getRangeAt(0);
        range.deleteContents();
        const br = document.createElement('br');
        range.insertNode(br);
        range.setStartAfter(br);
        range.collapse(true);
        selection.removeAllRanges();
        selection.addRange(range);
        el.dispatchEvent(new Event('input', { bubbles: true }));
      };

      const editableFromEventTarget = (target) => {
        if (!(target instanceof Element)) return null;

        if (target instanceof HTMLTextAreaElement) {
          if (target.disabled || target.readOnly) return null;
          return { kind: 'textarea', el: target };
        }

        const editable = target.closest('[contenteditable]');
        if (!editable || !(editable instanceof HTMLElement) || !editable.isContentEditable) {
          return null;
        }
        if (editable.getAttribute('contenteditable') === 'false') return null;
        if (editable.getAttribute('aria-disabled') === 'true') return null;
        return { kind: 'contenteditable', el: editable };
      };

      document.addEventListener('keydown', (event) => {
        if (event.isComposing || event.keyCode === 229) return;
        if (event.__polyphonySynthetic) return;
        if (window.__polyphonyEnterNewlineEnabled === false) return;

        const editable = editableFromEventTarget(event.target);
        if (!editable || isLoginField(editable.el)) return;
        if (event.key !== 'Enter' && event.code !== 'Enter') return;

        if (event.ctrlKey && !event.metaKey && !event.altKey) {
          event.preventDefault();
          event.stopImmediatePropagation();
          send(editable.el);
          return;
        }

        if (event.ctrlKey || event.metaKey || event.altKey) return;

        event.preventDefault();
        event.stopImmediatePropagation();
        if (editable.kind === 'textarea') {
          insertTextareaNewline(editable.el);
        } else {
          insertContentEditableNewline(editable.el);
        }
      }, true);
    })();
    """
}
