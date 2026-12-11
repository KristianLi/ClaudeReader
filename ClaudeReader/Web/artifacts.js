// ClaudeReader artifact collector.
// Runs in the reader's isolated content world, top frame only, on claude.ai.
// claude.ai is a single-page app, so it watches the route: it reports every
// route change, and on the Artifacts / library page it collects every
// `/artifact/<id>` link outside the left navigation, with its title and type.
// It does not depend on claude.ai's list markup (which changes): any link to
// an artifact counts, and its aria-label or text is the title. It only reads
// the page and scrolls the list to load everything; it never changes content.
(() => {
  if (window.__claudeReaderArtifacts || !location.hostname.endsWith("claude.ai")) { return; }
  window.__claudeReaderArtifacts = true;

  const post = (message) => {
    try { window.webkit.messageHandlers.claudeReader.postMessage(message); } catch (e) { /* handler gone */ }
  };
  const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

  // `/artifacts` (optionally `?only=artifacts`), or the library view it may redirect to.
  const isArtifactsPage = () => {
    const path = location.pathname.replace(/\/+$/, "");
    return path === "/artifacts"
      || (path === "/new" && new URLSearchParams(location.search).get("view") === "history");
  };

  // Artifact links in the page content (the left navigation also lists some).
  const links = () => [...document.querySelectorAll('a[href*="/artifact/"]')].filter((a) => !a.closest("nav"));
  const idOf = (link) => {
    const match = (link.getAttribute("href") || "").match(/\/artifact\/([A-Za-z0-9_-]+)/);
    return match ? match[1] : null;
  };
  const uniqueCount = () => new Set(links().map(idOf).filter(Boolean)).size;

  function scrollerOf(element) {
    for (let node = element && element.parentElement; node; node = node.parentElement) {
      const overflowY = window.getComputedStyle(node).overflowY;
      if ((overflowY === "auto" || overflowY === "scroll") && node.scrollHeight > node.clientHeight + 10) { return node; }
    }
    return document.scrollingElement;
  }

  const typeLabels = { Docs: "document", Sheets: "sheet", Slides: "slides", Designs: "design" };

  // Title: the link's aria-label (without a project suffix such as
  // "，在 Library 中" / ", in Library"), else the visible text of the link or its row.
  function titleOf(link) {
    const label = (link.getAttribute("aria-label") || "").replace(/(，在 .+ 中|, in .+)$/, "").trim();
    if (label) { return label; }
    const text = (link.innerText || "").trim();
    if (text) { return text.split("\n")[0].trim(); }
    const row = link.closest("li") || link.parentElement;
    for (const span of (row ? row.querySelectorAll('span[aria-hidden="true"]') : [])) {
      const value = (span.innerText || "").trim();
      if (value && !span.closest("button")) { return value; }
    }
    return "";
  }

  // Type: claude.ai's artifact mark when present, else a "Docs"/"Sheets" label in the row.
  function typeOf(link) {
    const row = link.closest("li") || link.parentElement;
    const mark = row && row.querySelector("[data-artifact-mark]");
    if (mark) { return mark.getAttribute("data-artifact-mark"); }
    for (const word of ((row && row.innerText) || "").split(/\s+/)) {
      if (typeLabels[word]) { return typeLabels[word]; }
    }
    return null;
  }

  function collect() {
    const byId = new Map();
    for (const link of links()) {
      const id = idOf(link);
      if (!id) { continue; }
      const title = titleOf(link);
      const existing = byId.get(id);
      if (!existing) {
        byId.set(id, { id: id, title: title, type: typeOf(link) });
      } else if (!existing.title && title) {
        existing.title = title;
      }
    }
    return [...byId.values()];
  }

  let collecting = false;
  async function collectAll() {
    collecting = true;
    try {
      // Wait for the list to render.
      const started = Date.now();
      while (links().length === 0) {
        if (!isArtifactsPage() || Date.now() - started > 20000) {
          post({ type: "artifactList", items: [] });
          return;
        }
        await sleep(500);
      }
      // Scroll to the end until no more items load (covers lazy loading).
      let last = -1;
      let stableRounds = 0;
      const scrollStarted = Date.now();
      while (stableRounds < 3 && Date.now() - scrollStarted < 45000 && isArtifactsPage()) {
        const list = links();
        const scroller = scrollerOf(list[list.length - 1]);
        if (scroller) { scroller.scrollTop = scroller.scrollHeight; }
        await sleep(700);
        const count = uniqueCount();
        stableRounds = count === last ? stableRounds + 1 : 0;
        last = count;
      }
      const scroller = scrollerOf(links()[0]);
      if (scroller) { scroller.scrollTop = 0; }
      post({ type: "artifactList", items: collect() });
    } finally {
      collecting = false;
    }
  }

  let lastRoute = null;
  function checkRoute() {
    const route = location.pathname + location.search;
    if (route === lastRoute) { return; }
    lastRoute = route;
    post({ type: "claudeRoute", path: location.pathname });
    if (isArtifactsPage() && !collecting) { collectAll(); }
  }
  checkRoute();
  setInterval(checkRoute, 1000);
})();
