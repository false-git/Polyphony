import Foundation

/// Muse アカウントタブ用。メッセージ本文の範囲選択 + コピーを Markdown にする。
///
/// Muse の「...」メニューからのコピーは Muse 自身が Markdown を生成するため、
/// ここでは範囲選択による copy イベントだけを対象にする。選択が collapsed、
/// メッセージ本文の外、または変換に失敗した場合は既定のコピーに任せる。
enum MuseCopyMarkdownScript {
    static let source = """
    (() => {
      if (window.__polyphonyMuseCopyInstalled) return;
      window.__polyphonyMuseCopyInstalled = true;

      const host = (location.hostname || '').toLowerCase();
      if (!(host === 'muse.ai' || host.endsWith('.muse.ai'))) return;
      if (host.startsWith('auth.') || host.includes('.auth.')) return;
      if (/(^|\\/)(login|signin|auth|oauth|logout)(\\/|$)/i.test(location.pathname || '')) return;

      // Muse のメッセージ本文。上から順に近い祖先を探す。
      const MESSAGE_BODY_SELECTOR = [
        '[data-hatch-assistant-message-body="true"]',
        '[data-hatch-user-message-body="true"]',
        '[data-testid*="hatch-chat-message-body" i]',
        '.hatch-chat-groupable-bubble'
      ].join(',');

      // 入力欄・ボタンなど、メッセージ本文ではない領域。
      const NON_MESSAGE_SELECTOR = [
        'textarea', 'input', 'select',
        '[contenteditable=""]', '[contenteditable="true"]',
        '[contenteditable="plaintext-only"]',
        '[role="textbox"]',
        'button', '[role="button"]'
      ].join(',');

      const SKIP_TAGS = new Set([
        'BUTTON', 'INPUT', 'TEXTAREA', 'SELECT', 'OPTION',
        'SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE',
        'SVG', 'IMG', 'CANVAS', 'VIDEO', 'AUDIO', 'IFRAME'
      ]);

      const BLOCK_TAGS = new Set([
        'ADDRESS', 'ARTICLE', 'ASIDE', 'DETAILS', 'DIALOG', 'DD', 'DIV', 'DL', 'DT',
        'FIELDSET', 'FIGCAPTION', 'FIGURE', 'FOOTER', 'FORM', 'HEADER', 'HGROUP',
        'LI', 'MAIN', 'NAV', 'P', 'SECTION', 'SUMMARY', 'TABLE', 'TBODY', 'TD',
        'TFOOT', 'TH', 'THEAD', 'TR'
      ]);

      const shouldSkip = (el) => {
        if (!el || el.nodeType !== 1) return false;
        if (SKIP_TAGS.has(el.tagName)) return true;
        if (el.getAttribute('aria-hidden') === 'true') return true;
        if (el.hidden) return true;

        const role = (el.getAttribute('role') || '').toLowerCase();
        if (role === 'button' || role === 'img' || role === 'presentation' || role === 'none') {
          return true;
        }
        return false;
      };

      const inlineText = (node) => {
        return (node.nodeValue || '')
          .replace(/\\u00a0/g, ' ')
          .replace(/\\s+/g, ' ');
      };

      const trimBlock = (lines) => {
        const result = lines.map((line) => line.replace(/[ \\t]+$/, ''));
        while (result.length && result[0] === '') result.shift();
        while (result.length && result[result.length - 1] === '') result.pop();
        return result;
      };

      const inlineCode = (el) => {
        const content = (el.textContent || '').replace(/\\s+/g, ' ').trim();
        if (!content) return '';

        const runs = content.match(/`+/g) || [];
        const longest = runs.reduce((max, run) => Math.max(max, run.length), 0);
        const fence = '`'.repeat(longest + 1);
        const pad = content.startsWith('`') || content.endsWith('`') ? ' ' : '';
        return fence + pad + content + pad + fence;
      };

      const renderInlineChildren = (el, ctx) => {
        let out = '';
        for (const child of el.childNodes) {
          out += renderInline(child, ctx);
        }
        return out;
      };

      const renderInline = (node, ctx) => {
        if (node.nodeType === 3) return inlineText(node);
        if (node.nodeType !== 1) return '';

        const el = node;
        if (shouldSkip(el)) return '';

        const tag = el.tagName;
        if (tag === 'BR') return '\\n';
        if (tag === 'CODE') return inlineCode(el);

        if (tag === 'STRONG' || tag === 'B') {
          const inner = renderInlineChildren(el, ctx);
          return inner.trim() ? '**' + inner + '**' : inner;
        }

        if (tag === 'EM' || tag === 'I') {
          const inner = renderInlineChildren(el, ctx);
          return inner.trim() ? '*' + inner + '*' : inner;
        }

        if (tag === 'DEL' || tag === 'S' || tag === 'STRIKE') {
          const inner = renderInlineChildren(el, ctx);
          return inner.trim() ? '~~' + inner + '~~' : inner;
        }

        if (tag === 'A') {
          const inner = renderInlineChildren(el, ctx);
          const text = inner.trim();
          if (!text) return inner;

          const href = (el.getAttribute('href') || '').trim();
          if (!href || href.startsWith('#') || /^javascript:/i.test(href)) return inner;
          return '[' + text + '](' + href + ')';
        }

        return renderInlineChildren(el, ctx);
      };

      const renderHeading = (el, ctx) => {
        const text = renderInlineChildren(el, ctx).replace(/\\s+/g, ' ').trim();
        if (!text) return [];
        const level = Math.min(6, Math.max(1, Number(el.tagName.slice(1)) || 1));
        return ['#'.repeat(level) + ' ' + text];
      };

      const renderPre = (el) => {
        const text = (el.textContent || '').replace(/\\n$/, '');
        if (!text.trim()) return [];
        return ['```', ...text.split('\\n'), '```'];
      };

      const renderBlockquote = (el, ctx) => {
        const inner = renderBlocks(el.childNodes, ctx);
        return inner.map((line) => line ? '> ' + line : '>');
      };

      const pushBlock = (lines, blockLines) => {
        const clean = trimBlock(blockLines);
        if (!clean.length) return;
        if (lines.length && lines[lines.length - 1] !== '') lines.push('');
        lines.push(...clean);
      };

      const renderBlocks = (nodes, ctx) => {
        const lines = [];
        let inline = '';

        const flush = () => {
          const text = inline;
          inline = '';
          const trimmed = text
            .replace(/[ \\t]+\\n/g, '\\n')
            .replace(/\\n[ \\t]+/g, '\\n')
            .trim();
          if (!trimmed) return;
          pushBlock(lines, trimmed.split('\\n'));
        };

        const nodeList = Array.from(nodes);
        for (let index = 0; index < nodeList.length; index += 1) {
          const node = nodeList[index];
          if (node.nodeType === 3) {
            inline += inlineText(node);
            continue;
          }
          if (node.nodeType !== 1) continue;

          const el = node;
          if (shouldSkip(el)) continue;

          const tag = el.tagName;
          if (tag === 'BR') {
            inline += '\\n';
          } else if (tag === 'UL' || tag === 'OL') {
            flush();
            pushBlock(lines, renderList(el, ctx || { listLevel: 0 }));
          } else if (tag === 'LI') {
            // cloneContents では、リストの途中を選ぶと li だけが断片の
            // 先頭に来ることがある。元の range からリストの種類と位置を補う。
            flush();
            const info = ctx && ctx.orphanList;
            const itemLines = [];
            while (index < nodeList.length) {
              const current = nodeList[index];
              if (current && current.nodeType === 3 && !current.nodeValue.trim()) {
                index += 1;
                continue;
              }
              if (
                !current ||
                current.nodeType !== 1 ||
                current.tagName !== 'LI' ||
                shouldSkip(current)
              ) break;

              if (info) {
                const marker = info.ordered ? (info.counter + '. ') : '- ';
                itemLines.push(...renderListItem(
                  current,
                  { listLevel: info.level },
                  info.level,
                  marker
                ));
                info.counter += 1;
              } else {
                itemLines.push(...renderListItem(
                  current,
                  ctx,
                  (ctx && ctx.listLevel) || 0,
                  '- '
                ));
              }
              index += 1;
            }
            index -= 1;
            pushBlock(lines, itemLines);
          } else if (/^H[1-6]$/.test(tag)) {
            flush();
            pushBlock(lines, renderHeading(el, ctx));
          } else if (tag === 'BLOCKQUOTE') {
            flush();
            pushBlock(lines, renderBlockquote(el, ctx));
          } else if (tag === 'PRE') {
            flush();
            pushBlock(lines, renderPre(el));
          } else if (tag === 'HR') {
            flush();
            pushBlock(lines, ['---']);
          } else if (BLOCK_TAGS.has(tag)) {
            flush();
            pushBlock(lines, renderBlocks(el.childNodes, ctx));
          } else {
            inline += renderInline(el, ctx);
          }
        }

        flush();
        return lines;
      };

      const renderBlockInListItem = (el, ctx, level) => {
        const tag = el.tagName;
        const nestedCtx = { listLevel: level + 1 };
        if (tag === 'UL' || tag === 'OL') return renderList(el, nestedCtx);
        if (/^H[1-6]$/.test(tag)) return renderHeading(el, nestedCtx);
        if (tag === 'PRE') return renderPre(el);
        if (tag === 'BLOCKQUOTE') return renderBlockquote(el, nestedCtx);
        if (tag === 'HR') return ['---'];
        return renderBlocks(el.childNodes, nestedCtx);
      };

      const renderListItem = (li, ctx, level, marker) => {
        const indent = '  '.repeat(level);
        const continuation = indent + '  ';
        const contentLines = [];
        const nestedLines = [];
        let inline = '';

        const flush = () => {
          const text = inline;
          inline = '';
          const trimmed = text
            .replace(/[ \\t]+\\n/g, '\\n')
            .replace(/\\n[ \\t]+/g, '\\n')
            .trim();
          if (!trimmed) return;
          pushBlock(contentLines, trimmed.split('\\n'));
        };

        for (const node of li.childNodes) {
          if (node.nodeType === 3) {
            inline += inlineText(node);
            continue;
          }
          if (node.nodeType !== 1) continue;

          const el = node;
          if (shouldSkip(el)) continue;

          const tag = el.tagName;
          if (tag === 'BR') {
            inline += '\\n';
          } else if (tag === 'UL' || tag === 'OL') {
            flush();
            nestedLines.push(...renderList(el, { listLevel: level + 1 }));
          } else if (
            /^H[1-6]$/.test(tag) ||
            tag === 'BLOCKQUOTE' ||
            tag === 'PRE' ||
            tag === 'HR' ||
            BLOCK_TAGS.has(tag)
          ) {
            flush();
            pushBlock(contentLines, renderBlockInListItem(el, ctx, level));
          } else {
            inline += renderInline(el, ctx);
          }
        }
        flush();

        const out = [];
        const body = trimBlock(contentLines);

        if (!body.length) {
          out.push(indent + marker.trimEnd());
        } else {
          out.push(indent + marker + body[0]);
          for (let i = 1; i < body.length; i += 1) {
            out.push(body[i] === '' ? '' : continuation + body[i]);
          }
        }
        out.push(...nestedLines);
        return out;
      };

      const renderList = (list, ctx) => {
        const level = (ctx && ctx.listLevel) || 0;
        const ordered = list.tagName === 'OL';

        let counter = parseInt(list.getAttribute('start') || '1', 10);
        if (!Number.isFinite(counter)) counter = 1;

        const out = [];
        for (const child of list.children) {
          if (child.tagName !== 'LI') continue;
          const marker = ordered ? (counter + '. ') : '- ';
          out.push(...renderListItem(child, ctx, level, marker));
          counter += 1;
        }
        return out;
      };

      const listContextForRange = (range) => {
        const startEl = range.startContainer.nodeType === 1
          ? range.startContainer
          : range.startContainer.parentElement;
        if (!startEl || typeof startEl.closest !== 'function') return null;

        const list = startEl.closest('ul,ol');
        if (!list) return null;

        let level = 0;
        let parent = list.parentElement;
        while (parent) {
          if (parent.tagName === 'UL' || parent.tagName === 'OL') level += 1;
          parent = parent.parentElement;
        }

        let counter = parseInt(list.getAttribute('start') || '1', 10);
        if (!Number.isFinite(counter)) counter = 1;

        const li = startEl.closest('li');
        if (li && li.parentElement === list) {
          const items = Array.from(list.children).filter((child) => child.tagName === 'LI');
          counter += Math.max(0, items.indexOf(li));
        }

        return {
          ordered: list.tagName === 'OL',
          level: level,
          counter: counter
        };
      };

      const normalizeMarkdown = (lines) => {
        const out = [];
        for (const line of lines) {
          const value = line.replace(/[ \\t]+$/, '');
          if (value === '' && out[out.length - 1] === '') continue;
          out.push(value);
        }
        while (out.length && out[0] === '') out.shift();
        while (out.length && out[out.length - 1] === '') out.pop();
        return out.join('\\n');
      };

      const rangeToMarkdown = (range) => {
        const fragment = range.cloneContents();
        const container = document.createElement('div');
        container.appendChild(fragment);
        return normalizeMarkdown(renderBlocks(container.childNodes, {
          listLevel: 0,
          orphanList: listContextForRange(range)
        }));
      };

      const resolveMessageBody = (node) => {
        if (!node) return null;
        const el = node.nodeType === 1 ? node : node.parentElement;
        if (!el || typeof el.closest !== 'function') return null;
        if (el.closest(NON_MESSAGE_SELECTOR)) return null;
        return el.closest(MESSAGE_BODY_SELECTOR);
      };

      const markdownForSelection = (selection) => {
        if (!selection || selection.rangeCount === 0 || selection.isCollapsed) return null;

        const range = selection.getRangeAt(0);
        if (range.collapsed) return null;

        const startBody = resolveMessageBody(range.startContainer);
        const endBody = resolveMessageBody(range.endContainer);
        if (!startBody || !endBody) return null;

        // 選択の開始点がバブルの余白、終了点が本文要素になることがある。
        // どちらかが他方を含む場合は同じメッセージとして扱う。
        if (startBody !== endBody &&
            !startBody.contains(endBody) &&
            !endBody.contains(startBody)) {
          return null;
        }

        const markdown = rangeToMarkdown(range);
        return markdown.trim() ? markdown : null;
      };

      window.__polyphonyRangeToMarkdown = rangeToMarkdown;
      window.__polyphonyMarkdownForSelection = () => markdownForSelection(window.getSelection());

      document.addEventListener('copy', (event) => {
        try {
          // スクリプトからの execCommand('copy') などには介入しない。
          // 「...」メニューのコピー経路を壊さないためのガード。
          if (!event.isTrusted) return;

          const markdown = markdownForSelection(window.getSelection());
          if (markdown === null) return;
          if (!event.clipboardData) return;

          event.clipboardData.setData('text/plain', markdown);
          event.preventDefault();
          event.stopImmediatePropagation();
        } catch (error) {
          // 変換できなかった場合は既定のコピーに任せる。
        }
      }, true);
    })();
    """
}
