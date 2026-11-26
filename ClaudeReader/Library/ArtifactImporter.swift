import Foundation
import Observation
import WebKit

/// One artifact found on claude.ai's Artifacts page.
struct ImportCandidate: Identifiable, Equatable {
    let id: String
    let title: String
    /// `document` for Claude Docs; other artifact types use other marks.
    let type: String?

    var isDoc: Bool { type == "document" }
    var url: URL { LinkParser.canonicalURL(forArtifactID: id) }
}

/// Experimental: reads the list on https://claude.ai/artifacts in a web view
/// that shares the reader's login. Depends on claude.ai's page markup, so it
/// can break when that changes; "Add Links" is the fallback.
@Observable
final class ArtifactImporter: NSObject {
    enum State: Equatable {
        case idle
        case loading(found: Int)
        case done([ImportCandidate])
        case needsLogin
        case failed(String)
    }

    static let artifactsURL = URL(string: "https://claude.ai/artifacts")!
    private static let handlerName = "claudeReaderImport"
    private static let world = WKContentWorld.world(name: "ClaudeReaderImport")

    private(set) var state: State = .idle
    let webView: WKWebView

    @ObservationIgnored private var timeoutTask: Task<Void, Never>?

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()  // same login as the reader
        configuration.applicationNameForUserAgent = WebViewModel.safariApplicationName()
        let controller = configuration.userContentController
        controller.addUserScript(WKUserScript(
            source: Self.scraperScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world
        ))
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1000, height: 800), configuration: configuration)
        super.init()
        controller.add(WeakImportHandler(self), contentWorld: Self.world, name: Self.handlerName)
        webView.navigationDelegate = self
    }

    func start() {
        state = .loading(found: 0)
        webView.load(URLRequest(url: Self.artifactsURL))
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(90))
            guard let self, !Task.isCancelled, case .loading = state else { return }
            state = .failed(L10n.string("import.error.timeout"))
        }
    }

    func cancel() {
        timeoutTask?.cancel()
        webView.stopLoading()
    }

    fileprivate func handle(_ body: Any) {
        guard let body = body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "progress":
            state = .loading(found: (body["count"] as? NSNumber)?.intValue ?? 0)
        case "needsLogin":
            timeoutTask?.cancel()
            state = .needsLogin
        case "result":
            timeoutTask?.cancel()
            let items = (body["items"] as? [[String: Any]]) ?? []
            var seen = Set<String>()
            let candidates: [ImportCandidate] = items.compactMap { item in
                guard let href = item["href"] as? String,
                      let id = LinkParser.artifactIDs(in: "claude.ai" + href).first,
                      seen.insert(id).inserted else { return nil }
                let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return ImportCandidate(id: id, title: title.isEmpty ? id : title, type: item["mark"] as? String)
            }
            state = candidates.isEmpty ? .failed(L10n.string("import.error.empty")) : .done(candidates)
        default:
            break
        }
    }

    /// Scrolls the lazy-loading list to the end, then reports every card.
    private static let scraperScript = #"""
    (() => {
      const post = (m) => { try { window.webkit.messageHandlers.claudeReaderImport.postMessage(m); } catch (e) {} };
      if (location.pathname.startsWith("/login")) { post({ type: "needsLogin" }); return; }
      if (!location.pathname.startsWith("/artifacts")) { return; }

      const cards = () => [...document.querySelectorAll("li[data-gallery-card]")];
      const scrollerOf = (el) => {
        for (let node = el && el.parentElement; node; node = node.parentElement) {
          const s = getComputedStyle(node).overflowY;
          if ((s === "auto" || s === "scroll") && node.scrollHeight > node.clientHeight) { return node; }
        }
        return document.scrollingElement;
      };
      const titleOf = (card, link) => {
        for (const span of card.querySelectorAll('span[aria-hidden="true"]')) {
          if (span.closest("button")) { continue; }
          const text = (span.innerText || "").trim();
          if (text) { return text; }
        }
        return link.getAttribute("aria-label") || "";
      };
      const collect = () => cards().map((card) => {
        const link = card.querySelector('a[href*="/artifact/"]');
        if (!link) { return null; }
        const mark = card.querySelector("[data-artifact-mark]");
        return { href: link.getAttribute("href"), title: titleOf(card, link),
                 mark: mark ? mark.getAttribute("data-artifact-mark") : null };
      }).filter(Boolean);

      const started = Date.now();
      let lastCount = -1, stableRounds = 0;
      const step = () => {
        const list = cards();
        if (location.pathname.startsWith("/login")) { post({ type: "needsLogin" }); return; }
        if (list.length > 0) {
          const scroller = scrollerOf(list[list.length - 1]);
          if (scroller) { scroller.scrollTop = scroller.scrollHeight; }
          stableRounds = list.length === lastCount ? stableRounds + 1 : 0;
          lastCount = list.length;
          post({ type: "progress", count: list.length });
        }
        const waitedTooLongForFirst = list.length === 0 && Date.now() - started > 20000;
        if (stableRounds >= 4 || waitedTooLongForFirst || Date.now() - started > 75000) {
          post({ type: "result", items: collect() });
        } else {
          setTimeout(step, 700);
        }
      };
      setTimeout(step, 1500);
    })();
    """#
}

extension ArtifactImporter: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    private func fail(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        timeoutTask?.cancel()
        state = .failed(error.localizedDescription)
    }
}

private final class WeakImportHandler: NSObject, WKScriptMessageHandler {
    weak var target: ArtifactImporter?

    init(_ target: ArtifactImporter) { self.target = target }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.handle(message.body)
    }
}
