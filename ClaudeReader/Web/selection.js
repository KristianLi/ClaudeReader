// ClaudeReader selection bridge.
// Runs in an isolated content world in every frame (claude.ai renders doc
// content inside a cross-origin iframe). It only READS the selection and
// never modifies the page's DOM or styles.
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

  document.addEventListener("selectionchange", () => schedule(400), { passive: true });
  document.addEventListener("mouseup", () => schedule(60), { capture: true, passive: true });
  document.addEventListener("keyup", (event) => {
    if (event.shiftKey) { schedule(150); }
  }, { capture: true, passive: true });
})();
