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
    var onSelection: ((SelectionPayload) -> Void)?

    /// True while the visible page is a sign-in page (used for the Google hint).
    var isOnLoginPage: Bool {
        guard let url = currentURL, let host = url.host() else { return false }
        if host.hasSuffix("accounts.google.com") { return true }
        return host.hasSuffix("claude.ai") && url.path().hasPrefix("/login")
    }

    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    override init() {
        let configuration = WKWebViewConfiguration()
        // Persistent store: cookies (claude.ai login) survive relaunches.
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = Self.safariApplicationName()
        configuration.preferences.isElementFullscreenEnabled = true

        let controller = configuration.userContentController
        if let source = Self.loadSelectionScript() {
            let script = WKUserScript(
                source: source,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: false,
                in: Self.contentWorld
            )
            controller.addUserScript(script)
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
        guard let body = message.body as? [String: Any],
              body["type"] as? String == "selection",
              let text = body["text"] as? String else { return }
        let payload = SelectionPayload(
            text: text,
            context: body["context"] as? String ?? text,
            offset: (body["offset"] as? NSNumber)?.intValue ?? 0,
            length: (body["length"] as? NSNumber)?.intValue ?? (text as NSString).length,
            frameHost: message.frameInfo.securityOrigin.host
        )
        onSelection?(payload)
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

    private static func loadSelectionScript() -> String? {
        guard let url = Bundle.main.url(forResource: "selection", withExtension: "js") else {
            assertionFailure("selection.js missing from the app bundle")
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
        if let scheme = url.scheme?.lowercased(), !["http", "https", "about", "blob", "data"].contains(scheme) {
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
