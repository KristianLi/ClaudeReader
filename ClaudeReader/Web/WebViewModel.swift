import AppKit
import Observation
import WebKit

/// A selection reported by the injected `selection.js`.
struct SelectionPayload: Equatable, Sendable {
    /// Exactly what the user selected.
    var text: String
    /// Surrounding text from the selection's paragraph.
    var context: String
    /// UTF-16 offset of the selection inside `context`.
    var offset: Int
    /// UTF-16 length of the selection inside `context` (may differ from `text`).
    var length: Int
    /// Host of the frame the selection came from (diagnostics).
    var frameHost: String
}

/// Owns the single WKWebView and everything configured on it.
@Observable
final class WebViewModel: NSObject {
    static let contentWorld = WKContentWorld.world(name: "ClaudeReader")
    static let messageHandlerName = "claudeReader"
    static let claudeLoginURL = URL(string: "https://claude.ai/login")!

    let webView: WKWebView

    private(set) var currentURL: URL?
    private(set) var pageTitle: String = ""
    private(set) var isLoading = false
    private(set) var canGoBack = false
    private(set) var canGoForward = false
    private(set) var lastError: String?

    /// Called on the main actor whenever the user selects text in any frame.
    @ObservationIgnored var onSelection: ((SelectionPayload) -> Void)?
    /// The doc frame finished loading (claude.ai content iframe, or the page itself).
    @ObservationIgnored var onDocFrameReady: (() -> Void)?
    /// The doc frame scrolled: (offset, maximum offset).
    @ObservationIgnored var onScroll: ((Double, Double) -> Void)?
    /// claude.ai changed route in the top frame (it is a single-page app).
    @ObservationIgnored var onClaudeRoute: ((String) -> Void)?
    /// The claude.ai Artifacts page was read: every item found (empty if none).
    @ObservationIgnored var onArtifactList: (([ImportedArtifact]) -> Void)?

    /// Frame that holds the doc content; used to restore scroll and find text.
    @ObservationIgnored private(set) var docFrame: WKFrameInfo?

    /// True while the visible page is a sign-in page (used for the Google hint).
    var isOnLoginPage: Bool {
        guard let url = currentURL, let host = url.host() else { return false }
        if host.hasSuffix("accounts.google.com") { return true }
        return host.hasSuffix("claude.ai") && url.path().hasPrefix("/login")
    }

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init(markdownHandler: MarkdownSchemeHandler? = nil) {
        let configuration = WKWebViewConfiguration()
        if let markdownHandler {
            configuration.setURLSchemeHandler(markdownHandler, forURLScheme: MarkdownSchemeHandler.scheme)
        }
        // Persistent store: cookies (claude.ai login) survive relaunches.
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = Self.safariApplicationName()
        configuration.preferences.isElementFullscreenEnabled = true

        let controller = configuration.userContentController
        // selection.js: every frame (claude.ai renders docs in a cross-origin iframe).
        // artifacts.js: top frame only, reads claude.ai's Artifacts page for import.
        for (name, mainFrameOnly) in [("selection", false), ("artifacts", true)] {
            guard let source = Self.loadScript(named: name) else { continue }
            controller.addUserScript(WKUserScript(
                source: source, injectionTime: .atDocumentEnd, forMainFrameOnly: mainFrameOnly, in: Self.contentWorld
            ))
        }

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true
        super.init()

        controller.add(WeakScriptMessageHandler(self), contentWorld: Self.contentWorld, name: Self.messageHandlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        observeWebView()
    }

    // MARK: Navigation

    func load(_ url: URL) {
        lastError = nil
        docFrame = nil
        webView.load(URLRequest(url: url))
    }

    func goBack() { webView.goBack() }
    func goForward() { webView.goForward() }
    func reload() { webView.reload() }

    func openLogin() { load(Self.claudeLoginURL) }

    /// Removes claude.ai cookies and storage from the persistent data store.
    func logOut() async {
        let store = webView.configuration.websiteDataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        let claudeRecords = records.filter { record in
            let name = record.displayName.lowercased()
            return name.contains("claude.ai") || name.contains("claudeusercontent.com")
                || name.contains("anthropic.com")
        }
        await store.removeData(ofTypes: types, for: claudeRecords)
        load(Self.claudeLoginURL)
    }

    // MARK: Messages

    fileprivate func handle(_ message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "selection":
            handleSelection(body, frame: message.frameInfo)
        case "ready":
            docFrame = message.frameInfo
            onDocFrameReady?()
        case "scroll":
            guard let y = (body["y"] as? NSNumber)?.doubleValue,
                  let max = (body["max"] as? NSNumber)?.doubleValue else { return }
            docFrame = message.frameInfo
            onScroll?(y, max)
        case "claudeRoute":
            guard message.frameInfo.isMainFrame, let path = body["path"] as? String else { return }
            onClaudeRoute?(path)
        case "artifactList":
            guard message.frameInfo.isMainFrame else { return }
            let items = (body["items"] as? [[String: Any]] ?? []).compactMap { item -> ImportedArtifact? in
                guard let id = item["id"] as? String, !id.isEmpty else { return nil }
                return ImportedArtifact(id: id, title: item["title"] as? String ?? "", type: item["type"] as? String)
            }
            onArtifactList?(items)
        default:
            break
        }
    }

    private func handleSelection(_ body: [String: Any], frame: WKFrameInfo) {
        guard let text = body["text"] as? String else { return }
        let payload = SelectionPayload(
            text: text,
            context: body["context"] as? String ?? text,
            offset: (body["offset"] as? NSNumber)?.intValue ?? 0,
            length: (body["length"] as? NSNumber)?.intValue ?? (text as NSString).length,
            frameHost: frame.securityOrigin.host
        )
        onSelection?(payload)
    }

    // MARK: Doc frame actions

    /// Scrolls the doc frame to `y` once its content is tall enough.
    /// Returns the offset reached, or `nil` if it timed out or there is no doc frame.
    func restoreScroll(to y: Double) async -> Double? {
        guard let docFrame else { return nil }
        let result = try? await webView.callAsyncJavaScript(
            "return await window.__claudeReaderRestoreScroll(y);",
            arguments: ["y": y], in: docFrame, contentWorld: Self.contentWorld
        )
        guard let reached = (result as? NSNumber)?.doubleValue, reached >= 0 else { return nil }
        return reached
    }

    /// Scrolls the doc to the element with this id (Markdown headings).
    func scrollToElement(id: String) async {
        _ = try? await webView.callAsyncJavaScript(
            "const el = document.getElementById(id); if (el) { el.scrollIntoView({ block: 'start' }); } return !!el;",
            arguments: ["id": id], in: docFrame, contentWorld: Self.contentWorld
        )
    }

    /// Finds, scrolls to, and selects `text` in the doc frame. Returns whether it was found.
    @discardableResult
    func find(_ text: String) async -> Bool {
        guard let docFrame else { return false }
        let result = try? await webView.callAsyncJavaScript(
            "return window.__claudeReaderFind(text);",
            arguments: ["text": text], in: docFrame, contentWorld: Self.contentWorld
        )
        return (result as? NSNumber)?.boolValue ?? false
    }

    // MARK: Helpers

    private func observeWebView() {
        observations = [
            webView.observe(\.url, options: [.initial, .new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.currentURL = webView.url }
            },
            webView.observe(\.title, options: [.initial, .new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.pageTitle = webView.title ?? "" }
            },
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.isLoading = webView.isLoading }
            },
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.canGoBack = webView.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] webView, _ in
                MainActor.assumeIsolated { self?.canGoForward = webView.canGoForward }
            },
        ]
    }

    private static func loadScript(named name: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "js") else {
            assertionFailure("\(name).js missing from the app bundle")
            return nil
        }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// "Version/x Safari/605.1.15", so claude.ai treats the view like Safari.
    private static func safariApplicationName() -> String {
        let safari = Bundle(path: "/Applications/Safari.app")
        let version = safari?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "26.0"
        return "Version/\(version) Safari/605.1.15"
    }

    /// Hosts that should stay inside the reader (doc pages, sign-in flows).
    static func isInAppHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        let allowed = ["claude.ai", "claudeusercontent.com", "anthropic.com", "google.com",
                       "googleusercontent.com", "gstatic.com", "apple.com", "cloudflare.com"]
        return allowed.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

// MARK: - WKNavigationDelegate

extension WebViewModel: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .allow }
        // Only top-level, user-initiated link clicks to foreign sites go to the browser.
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        if isMainFrame, navigationAction.navigationType == .linkActivated,
           ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
           !Self.isInAppHost(url.host()) {
            NSWorkspace.shared.open(url)
            return .cancel
        }
        if let scheme = url.scheme?.lowercased(), !["http", "https", "about", "blob", "data", MarkdownSchemeHandler.scheme].contains(scheme) {
            NSWorkspace.shared.open(url)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        record(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        record(error)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        lastError = nil
    }

    private func record(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled { return }
        lastError = error.localizedDescription
    }
}

// MARK: - WKUIDelegate

extension WebViewModel: WKUIDelegate {
    /// `target=_blank` / `window.open`: keep claude.ai pages in this view, send others to the browser.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if Self.isInAppHost(url.host()) {
                webView.load(URLRequest(url: url))
            } else {
                NSWorkspace.shared.open(url)
            }
        }
        return nil
    }
}

// MARK: - Weak handler (WKUserContentController retains its handlers)

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WebViewModel?

    init(_ target: WebViewModel) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.handle(message)
    }
}
