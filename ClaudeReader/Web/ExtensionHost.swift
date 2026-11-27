import AppKit
import Observation
import OSLog
import WebKit

private let log = Logger(subsystem: "dev.claudereader.ClaudeReader", category: "extension")

/// Experimental: hosts the user's installed Eudic Safari Web Extension inside
/// the reader using WebKit's app-hosted extension API (macOS 15.4+).
///
/// The reader presents itself to the extension as one window with one tab.
/// Features that need Eudic's desktop app (native messaging) are not available.
@Observable
final class ExtensionHost: NSObject {
    enum Status: Equatable {
        case disabled
        case notInstalled
        case loading
        case loaded
        case failed(String)
    }

    static let eudicBundleID = "com.eusoft.eudic"
    /// Fixed identifier, so the extension's own storage (settings, login state) persists.
    private static let controllerID = UUID(uuidString: "6E0B7C1A-3F55-4E59-9D1C-2B7E0C9A41D3")!

    let controller: WKWebExtensionController
    private(set) var status: Status = .disabled
    private(set) var context: WKWebExtensionContext?
    /// Toolbar icon and label of the extension's action, refreshed when it changes.
    private(set) var actionIcon: NSImage?
    private(set) var actionLabel: String = "Eudic"

    @ObservationIgnored let window = ReaderExtensionWindow()
    @ObservationIgnored let tab = ReaderExtensionTab()

    override init() {
        let configuration = WKWebExtensionController.Configuration(identifier: Self.controllerID)
        configuration.defaultWebsiteDataStore = .default()  // shares cookies (Eudic login) with the reader
        controller = WKWebExtensionController(configuration: configuration)
        super.init()
        controller.delegate = self
        window.tab = tab
        tab.window = window
    }

    /// Eudic's Safari Web Extension inside the installed Eudic app, if any.
    static var eudicExtensionURL: URL? {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: eudicBundleID) else { return nil }
        let plugIns = app.appendingPathComponent("Contents/PlugIns", isDirectory: true)
        let candidates = (try? FileManager.default.contentsOfDirectory(at: plugIns, includingPropertiesForKeys: nil)) ?? []
        return candidates.first { url in
            guard url.pathExtension == "appex", let info = Bundle(url: url)?.infoDictionary,
                  let ext = info["NSExtension"] as? [String: Any] else { return false }
            return ext["NSExtensionPointIdentifier"] as? String == "com.apple.Safari.web-extension"
        }
    }

    static var isEudicInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: eudicBundleID) != nil
    }

    /// Attaches the reader's web view as the extension's tab.
    func attach(webView: WKWebView) {
        tab.webView = webView
    }

    func setEnabled(_ enabled: Bool) async {
        if enabled {
            await load()
        } else {
            unload()
        }
    }

    func load() async {
        guard context == nil else { return }
        guard let url = Self.eudicExtensionURL, let bundle = Bundle(url: url) else {
            status = .notInstalled
            return
        }
        status = .loading
        do {
            let webExtension = try await WKWebExtension(appExtensionBundle: bundle)
            let context = WKWebExtensionContext(for: webExtension)
            context.isInspectable = true
            context.inspectionName = "Eudic (ClaudeReader)"
            // The user chose to run this extension: grant what it asks for.
            for permission in webExtension.requestedPermissions {
                context.setPermissionStatus(.grantedExplicitly, for: permission)
            }
            for pattern in webExtension.allRequestedMatchPatterns {
                context.setPermissionStatus(.grantedExplicitly, for: pattern)
            }
            context.hasAccessToPrivateData = false
            try controller.load(context)
            self.context = context

            controller.didOpenWindow(window)
            controller.didFocusWindow(window)
            controller.didOpenTab(tab)
            controller.didActivateTab(tab)

            let errors = (webExtension.errors + context.errors).map(\.localizedDescription)
            log.info("Eudic extension loaded (\(webExtension.displayVersion ?? "?", privacy: .public)); errors: \(errors, privacy: .public)")
            status = .loaded
            refreshAction()
        } catch {
            log.error("Eudic extension failed to load: \(error.localizedDescription, privacy: .public)")
            status = .failed(error.localizedDescription)
        }
    }

    func unload() {
        if let context { try? controller.unload(context) }
        context = nil
        actionIcon = nil
        status = .disabled
    }

    /// Tell the extension the tab's URL / title / loading state changed.
    func tabDidChange() {
        guard context != nil else { return }
        controller.didChangeTabProperties([.URL, .title, .loading], for: tab)
    }

    /// Toolbar button: runs the extension's action (normally opens its popup).
    func performAction() {
        guard let context else { return }
        context.performAction(for: tab)
    }

    /// Opens the extension's options page in the reader, if it has one.
    var optionsPageURL: URL? { context?.optionsPageURL }

    fileprivate func refreshAction() {
        guard let action = context?.action(for: tab) else { return }
        actionIcon = action.icon(for: CGSize(width: 18, height: 18))
        if !action.label.isEmpty { actionLabel = action.label }
    }

}

// MARK: - Controller delegate

extension ExtensionHost: WKWebExtensionControllerDelegate {
    func webExtensionController(
        _ controller: WKWebExtensionController, openWindowsFor extensionContext: WKWebExtensionContext
    ) -> [any WKWebExtensionWindow] {
        [window]
    }

    func webExtensionController(
        _ controller: WKWebExtensionController, focusedWindowFor extensionContext: WKWebExtensionContext
    ) -> (any WKWebExtensionWindow)? {
        window
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        presentActionPopup action: WKWebExtension.Action,
        for context: WKWebExtensionContext,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        guard let popover = action.popupPopover, let webView = tab.webView else {
            completionHandler(nil)
            return
        }
        // Anchor at the top-right of the page, under the toolbar button.
        let bounds = webView.bounds
        let anchor = CGRect(x: bounds.maxX - 60, y: bounds.maxY - 2, width: 40, height: 2)
        popover.behavior = .transient
        popover.show(relativeTo: anchor, of: webView, preferredEdge: .minY)
        completionHandler(nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        didUpdate action: WKWebExtension.Action,
        forExtensionContext context: WKWebExtensionContext
    ) {
        refreshAction()
    }

    /// No Eudic desktop app is reachable from here; report that to the extension.
    func webExtensionController(
        _ controller: WKWebExtensionController,
        sendMessage message: Any,
        toApplicationWithIdentifier applicationIdentifier: String?,
        for extensionContext: WKWebExtensionContext,
        replyHandler: @escaping (Any?, (any Error)?) -> Void
    ) {
        log.debug("Native message from extension ignored")
        replyHandler(nil, NSError(domain: "ClaudeReader", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Native messaging is not available in ClaudeReader",
        ]))
    }

    /// The extension wants a new tab: show the page in the reader, or the browser for other sites.
    func webExtensionController(
        _ controller: WKWebExtensionController,
        openNewTabUsing configuration: WKWebExtension.TabConfiguration,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void
    ) {
        if let url = configuration.url {
            if WebViewModel.isInAppHost(url.host()) || url.scheme == "webkit-extension" {
                tab.webView?.load(URLRequest(url: url))
                completionHandler(tab, nil)
                return
            }
            NSWorkspace.shared.open(url)
        }
        completionHandler(nil, nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissions permissions: Set<WKWebExtension.Permission>,
        in tab: (any WKWebExtensionTab)?,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping (Set<WKWebExtension.Permission>, Date?) -> Void
    ) {
        completionHandler(permissions, nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissionToAccess urls: Set<URL>,
        in tab: (any WKWebExtensionTab)?,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping (Set<URL>, Date?) -> Void
    ) {
        completionHandler(urls, nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissionMatchPatterns matchPatterns: Set<WKWebExtension.MatchPattern>,
        in tab: (any WKWebExtensionTab)?,
        for extensionContext: WKWebExtensionContext,
        completionHandler: @escaping (Set<WKWebExtension.MatchPattern>, Date?) -> Void
    ) {
        completionHandler(matchPatterns, nil)
    }
}

// MARK: - Window and tab adapters

/// The reader window as the extension sees it.
final class ReaderExtensionWindow: NSObject, WKWebExtensionWindow {
    weak var tab: ReaderExtensionTab?

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] {
        tab.map { [$0] } ?? []
    }

    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { tab }

    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .normal }

    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState { .normal }

    func isPrivate(for context: WKWebExtensionContext) -> Bool { false }

    func frame(for context: WKWebExtensionContext) -> CGRect {
        tab?.webView?.window?.frame ?? .zero
    }

    func screenFrame(for context: WKWebExtensionContext) -> CGRect {
        tab?.webView?.window?.screen?.frame ?? NSScreen.main?.frame ?? .zero
    }
}

/// The reader's single web view as the extension's tab.
final class ReaderExtensionTab: NSObject, WKWebExtensionTab {
    weak var webView: WKWebView?
    weak var window: ReaderExtensionWindow?

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { window }

    func indexInWindow(for context: WKWebExtensionContext) -> Int { 0 }

    func webView(for context: WKWebExtensionContext) -> WKWebView? { webView }

    func title(for context: WKWebExtensionContext) -> String? { webView?.title }

    func url(for context: WKWebExtensionContext) -> URL? { webView?.url }

    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !(webView?.isLoading ?? false) }

    func isSelected(for context: WKWebExtensionContext) -> Bool { true }

    func size(for context: WKWebExtensionContext) -> CGSize { webView?.bounds.size ?? .zero }

    func zoomFactor(for context: WKWebExtensionContext) -> Double { Double(webView?.pageZoom ?? 1) }

    func loadURL(_ url: URL, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        webView?.load(URLRequest(url: url))
        completionHandler(nil)
    }

    func reload(fromOrigin: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if fromOrigin { webView?.reloadFromOrigin() } else { webView?.reload() }
        completionHandler(nil)
    }

    func goBack(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        webView?.goBack()
        completionHandler(nil)
    }

    func goForward(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        webView?.goForward()
        completionHandler(nil)
    }
}
