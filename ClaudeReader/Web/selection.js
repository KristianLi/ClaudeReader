// ClaudeReader bridge.
// Runs in an isolated content world in every frame (claude.ai renders doc
// content inside a cross-origin iframe). It reads the selection and the
// scroll position, and can restore the scroll position. It never modifies
// the page's DOM or styles.
(() => {
  if (window.__claudeReaderSelectionBridge) { return; }
  window.__claudeReaderSelectionBridge = true;

  const CONTEXT_CHARS = 800;
  const BLOCK_DISPLAY = /^(block|list-item|table-cell|table-caption|flex|grid|flow-root)$/;
  let timer = null;
  let lastText = "";

  function post(message) {
    try {
      window.webkit.messageHandlers.claudeReader.postMessage(message);
    } catch (e) {
      // Handler unavailable (e.g. page torn down) — ignore.
    }
  }

  // Nearest block-level ancestor, so the context is the surrounding paragraph.
  function blockFor(node) {
    let el = node && node.nodeType === Node.ELEMENT_NODE ? node : node && node.parentElement;
    while (el && el !== document.body && el !== document.documentElement) {
      const display = window.getComputedStyle(el).display;
      if (BLOCK_DISPLAY.test(display)) { return el; }
      el = el.parentElement;
    }
    return document.body || document.documentElement;
  }

  function report() {
    const selection = window.getSelection();
    if (!selection || selection.rangeCount === 0 || selection.isCollapsed) {
      lastText = "";
      return;
    }
    const text = selection.toString();
    if (!text.trim() || text === lastText) { return; }
    lastText = text;

    const range = selection.getRangeAt(0);
    const block = blockFor(range.commonAncestorContainer);
    let context = text;
    let offset = 0;
    // Length in the same units as `offset` (Range.toString(), which, unlike
    // Selection.toString(), adds no newlines between blocks).
    let length = text.length;
    try {
      // Range.toString() and textContent both concatenate text nodes, so the
      // length of `before` is the selection's UTF-16 offset in the block.
      const pre = document.createRange();
      pre.selectNodeContents(block);
      pre.setEnd(range.startContainer, range.startOffset);
      const before = pre.toString();
      const full = block.textContent || "";
      const start = Math.max(0, before.length - CONTEXT_CHARS);
      offset = before.length - start;
      length = range.toString().length;
      context = full.slice(start, before.length + length + CONTEXT_CHARS);
    } catch (e) {
      context = text;
      offset = 0;
      length = text.length;
    }

    post({ type: "selection", text: text, context: context, offset: offset, length: length, frame: location.host });
  }

  function schedule(delay) {
    clearTimeout(timer);
    timer = setTimeout(report, delay);
  }

  // ---- Reading position -------------------------------------------------
  // The doc frame is claude.ai's content iframe, or the top page for other sites.
  const host = location.hostname;
  const isDocFrame = host.endsWith("claudeusercontent.com")
    || (window === window.top && !host.endsWith("claude.ai"));
  let scroller = null;
  let scrollTimer = null;

  function scrollableHeight(el) { return el ? el.scrollHeight - el.clientHeight : 0; }

  // The element that actually scrolls the doc: the page itself, or the
  // largest scrollable element (single-page apps often scroll an inner div).
  function findScroller() {
    if (scroller && scroller.isConnected && scrollableHeight(scroller) > 50) { return scroller; }
    let best = document.scrollingElement;
    let bestHeight = scrollableHeight(best);
    for (const el of document.querySelectorAll("body *")) {
      const extra = el.scrollHeight - el.clientHeight;
      if (extra <= bestHeight + 50) { continue; }
      const overflowY = window.getComputedStyle(el).overflowY;
      if (overflowY === "auto" || overflowY === "scroll") { best = el; bestHeight = extra; }
    }
    scroller = best;
    return best;
  }

  function reportScroll() {
    const el = findScroller();
    if (!el) { return; }
    post({ type: "scroll", y: el.scrollTop, max: scrollableHeight(el) });
  }

  if (isDocFrame) {
    // Scroll events do not bubble, but they can be captured on the document.
    document.addEventListener("scroll", (event) => {
      const target = event.target === document ? document.scrollingElement : event.target;
      if (target && target.nodeType === Node.ELEMENT_NODE
          && scrollableHeight(target) > scrollableHeight(scroller) + 50) {
        scroller = target;
      }
      if (scrollTimer) { return; }
      scrollTimer = setTimeout(() => { scrollTimer = null; reportScroll(); }, 500);
    }, { capture: true, passive: true });

    // Restores a saved position once the content is tall enough (React renders
    // late). Resolves to the position reached, or -1 after 10 s.
    window.__claudeReaderRestoreScroll = (y) => new Promise((resolve) => {
      const started = Date.now();
      const attempt = () => {
        scroller = null;
        const el = findScroller();
        if (el && scrollableHeight(el) >= y - 5) {
          el.scrollTop = y;
          resolve(el.scrollTop);
        } else if (Date.now() - started > 10000) {
          resolve(-1);
        } else {
          setTimeout(attempt, 200);
        }
      };
      attempt();
    });

    // Scrolls to and selects the text (like ⌘F); does not edit the page.
    window.__claudeReaderFind = (text) => {
      const selection = window.getSelection();
      if (selection) { selection.removeAllRanges(); }
      return window.find(text, false, false, true, false, true, false);
    };

    post({ type: "ready" });
  }

  document.addEventListener("selectionchange", () => schedule(400), { passive: true });
  document.addEventListener("mouseup", () => schedule(60), { capture: true, passive: true });
  document.addEventListener("keyup", (event) => {
    if (event.shiftKey) { schedule(150); }
  }, { capture: true, passive: true });
})();
