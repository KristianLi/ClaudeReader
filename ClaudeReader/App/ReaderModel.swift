import AppKit
import Foundation
import Observation
import OSLog

private let log = Logger(subsystem: "dev.claudereader.ClaudeReader", category: "selection")

/// What the translation sidebar shows for the current selection.
struct Lookup: Equatable {
    enum TranslationState: Equatable {
        case loading
        case done(String)
        case failed(String)
        /// Text is already Chinese/Japanese; nothing to translate.
        case notNeeded
        /// Language pack missing; the panel shows the download card instead.
        case needsPack
    }

    var selection: String
    var sentence: String
    var word: String?
    var definition: String?
    var translation: TranslationState
}

/// App-wide state: the web view, the library, translation, and the current lookup.
@Observable
final class ReaderModel {
    /// One instance per app: SwiftUI may evaluate `App.init` more than once.
    static let shared = ReaderModel()

    let extensions = ExtensionHost()
    let markdown = MarkdownSchemeHandler()
    let web: WebViewModel
    let translator = Translator()
    let library: LibraryStore

    private(set) var lookup: Lookup?
    var linkError: String?
    /// Incremented by the "Open Link…" command to focus the link field.
    var focusLinkFieldToken = 0

    /// Headings of rendered Markdown docs, for the Contents popover.
    private(set) var headings: [UUID: [MarkdownHeading]] = [:]

    @ObservationIgnored private var lookupTask: Task<Void, Never>?
    /// Doc whose scroll position is being recorded. Recording starts only after
    /// the saved position was restored, so an early "top of page" report
    /// cannot overwrite it.
    @ObservationIgnored private var scrollTrackingDocID: UUID?
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?

    /// The library doc shown in the web view, if any.
    var currentDoc: DocItem? {
        library.doc(matching: web.currentURL)
    }

    private init() {
        web = WebViewModel(extensionController: extensions.controller, markdownHandler: markdown)
        // Developer convenience: `-useTemporaryLibrary YES` keeps test runs out of the real library.
        if UserDefaults.standard.bool(forKey: "useTemporaryLibrary") {
            library = LibraryStore(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("ClaudeReader-test-library", isDirectory: true))
        } else {
            library = LibraryStore()
        }
        web.onSelection = { [weak self] payload in
            self?.handleSelection(payload)
        }
        web.onDocFrameReady = { [weak self] in
            self?.restoreReadingPosition()
        }
        web.onScroll = { [weak self] y, max in
            self?.recordScroll(y: y, max: max)
        }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [library] _ in
            MainActor.assumeIsolated { library.flush() }
        }
        markdown.resolveFile = { [weak self] id in self?.library.resolveFile(for: id) }
        markdown.resolveFolder = { [weak self] id in self?.library.resolveFolder(for: id) }
        markdown.onRendered = { [weak self] id, headings in self?.headings[id] = headings }
        extensions.attach(webView: web.webView)
        web.onNavigationChange = { [weak self] in
            self?.extensions.tabDidChange()
        }
        Task { await translator.refreshStatus() }
        if UserDefaults.standard.object(forKey: "eudicExtensionEnabled") as? Bool ?? true {
            Task { await extensions.load() }
        }

        // Developer convenience: `-openURL <link>` or `-openMarkdown <path>` opens it at launch.
        if let link = UserDefaults.standard.string(forKey: "openURL") {
            open(link: link)
        } else if let path = UserDefaults.standard.string(forKey: "openMarkdown") {
            addMarkdownFiles([URL(fileURLWithPath: path)])
        } else if let last = library.doc(id: library.lastOpenedDocID) {
            open(last)
        }
    }

    // MARK: Opening docs

    /// Accepts a pasted link (with or without `https://`), adds it to the library and opens it.
    @discardableResult
    func open(link raw: String) -> Bool {
        guard let url = Self.normalizedURL(from: raw) else {
            linkError = L10n.string("link.error.invalid")
            return false
        }
        linkError = nil
        open(library.addDoc(url: url))
        return true
    }

    func open(_ doc: DocItem) {
        if currentDoc?.id != doc.id {
            lookupTask?.cancel()
            lookup = nil
        }
        scrollTrackingDocID = nil
        library.markOpened(doc.id)
        web.load(doc.url)
    }

    // MARK: Local Markdown

    var currentHeadings: [MarkdownHeading] {
        guard let doc = currentDoc, doc.isLocalFile else { return [] }
        return headings[doc.id] ?? []
    }

    /// True when the open doc is a local file that can no longer be read.
    var isCurrentFileMissing: Bool {
        guard let doc = currentDoc, doc.isLocalFile else { return false }
        return library.resolveFile(for: doc.id) == nil
    }

    /// Adds Markdown files to the library and opens the first one.
    func addMarkdownFiles(_ urls: [URL]) {
        let docs = urls.filter(MarkdownSchemeHandler.isMarkdownFile).reversed().compactMap(library.addLocalFile)
        if let first = docs.last { open(first) }
    }

    func chooseMarkdownFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md")!, .init(filenameExtension: "markdown")!]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = L10n.string("markdown.open.message")
        guard panel.runModal() == .OK else { return }
        addMarkdownFiles(panel.urls)
    }

    func relocateFile(for doc: DocItem) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "md")!, .init(filenameExtension: "markdown")!]
        panel.message = L10n.string("markdown.locate.message")
        if let path = doc.filePath { panel.directoryURL = URL(fileURLWithPath: path).deletingLastPathComponent() }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        library.relocate(doc.id, to: url)
        open(doc)
    }

    /// Lets relative images load by granting read access to the file's folder.
    func grantFolderAccess(for doc: DocItem) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = L10n.string("markdown.folder.prompt")
        panel.message = L10n.string("markdown.folder.message")
        if let path = doc.filePath { panel.directoryURL = URL(fileURLWithPath: path).deletingLastPathComponent() }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        library.setFolderBookmark(url, for: doc.id)
        if currentDoc?.id == doc.id { web.reload() }
    }

    func showInFinder(_ doc: DocItem) {
        guard let path = doc.filePath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func scrollToHeading(_ heading: MarkdownHeading) {
        Task { await web.scrollToElement(id: heading.id) }
    }

    // MARK: Eudic

    /// Looks the word up in the Eudic app (`eudic://dict/…`, or its small popup window `eudic://lp-dict/…`).
    func openInEudic(_ word: String) {
        guard let url = Self.eudicLookupURL(for: word, style: UserDefaults.standard.string(forKey: "eudicLookupStyle")) else { return }
        NSWorkspace.shared.open(url)
    }

    nonisolated static func eudicLookupURL(for word: String, style: String?) -> URL? {
        let term = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        guard let encoded = term.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        let path = style == "lp-dict" ? "lp-dict" : "dict"
        return URL(string: "eudic://\(path)/\(encoded)")
    }

    /// Eudic website login in a small window; the session cookie it sets is shared with the extension.
    func openEudicLogin() {
        extensions.openLoginWindow()
    }

    func setEudicExtensionEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: "eudicExtensionEnabled")
        Task {
            await extensions.setEnabled(enabled)
            // Content scripts attach on navigation; reload so the change shows now.
            if web.currentURL != nil { web.reload() }
        }
    }

    var isEudicExtensionEnabled: Bool {
        UserDefaults.standard.object(forKey: "eudicExtensionEnabled") as? Bool ?? true
    }

    func deleteDoc(_ doc: DocItem) {
        let wasCurrent = currentDoc?.id == doc.id
        library.deleteDoc(doc.id)
        if wasCurrent {
            lookup = nil
            web.load(URL(string: "about:blank")!)
        }
    }

    /// Labels the current doc with the page title once loading has finished.
    func updatePageTitleIfNeeded() {
        let title = web.pageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !web.isLoading, let doc = currentDoc, !title.isEmpty,
              title != "Claude", !title.hasPrefix("http") else { return }
        library.setPageTitle(title, for: doc.id)
    }

    // MARK: Reading position

    private func restoreReadingPosition() {
        guard let doc = currentDoc else { return }
        scrollTrackingDocID = nil
        guard let position = library.scrollPosition(for: doc.id), position.y > 1 else {
            scrollTrackingDocID = doc.id
            return
        }
        Task {
            _ = await web.restoreScroll(to: position.y)
            if currentDoc?.id == doc.id { scrollTrackingDocID = doc.id }
        }
    }

    private func recordScroll(y: Double, max: Double) {
        guard let id = scrollTrackingDocID, id == currentDoc?.id else { return }
        library.setScrollPosition(ScrollPosition(y: y, max: max), for: id)
    }

    // MARK: Saved entries

    var isCurrentLookupSaved: Bool {
        guard let lookup, let doc = currentDoc else { return false }
        return library.isSaved(lookup, docID: doc.id)
    }

    var canSaveCurrentLookup: Bool {
        guard let lookup, currentDoc != nil else { return false }
        return lookup.translation != .loading
    }

    func toggleSaveCurrentLookup() {
        guard let lookup, let doc = currentDoc, canSaveCurrentLookup else { return }
        library.toggleSave(lookup, docID: doc.id)
    }

    /// Scrolls to and selects a saved entry's text in the doc.
    func reveal(_ entry: SavedEntry) {
        Task {
            if await web.find(entry.sentence) { return }
            _ = await web.find(entry.selection.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    nonisolated static func normalizedURL(from raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://"), !text.lowercased().hasPrefix("https://") {
            text = "https://" + text
        }
        guard let url = URL(string: text), let host = url.host(),
              host.contains(".") || host == "localhost" else { return nil }
        return url
    }

    /// Same doc ignoring the fragment (the fragment picks a tab inside the doc).
    nonisolated static func sameDoc(_ a: URL, _ b: URL) -> Bool {
        a.host() == b.host() && a.path() == b.path()
    }

    // MARK: Selection → lookup

    func handleSelection(_ payload: SelectionPayload) {
        let sentence = SentenceExtractor.sentences(
            selection: payload.text, context: payload.context,
            utf16Offset: payload.offset, utf16Length: payload.length
        )
        guard !sentence.isEmpty else { return }
        log.info("Selection from \(payload.frameHost, privacy: .public): \(sentence.count) chars")

        var word: String?
        var definition: String?
        if SentenceExtractor.isSingleWord(payload.text) {
            let cleaned = SentenceExtractor.cleanWord(payload.text)
            word = cleaned
            definition = DictionaryLookup.definition(for: cleaned)
        }

        let state: Lookup.TranslationState
        if SentenceExtractor.isLikelyChinese(sentence) {
            state = .notNeeded
        } else if let cached = translator.cachedTranslation(for: sentence) {
            state = .done(cached)
        } else if translator.packStatus == .needsDownload || translator.packStatus == .unsupported {
            state = .needsPack
        } else {
            state = .loading
        }

        lookup = Lookup(
            selection: payload.text, sentence: sentence, word: word, definition: definition, translation: state
        )
        if state == .loading { startTranslation(of: sentence) }
    }

    /// Re-run translation for the current lookup (e.g. after the pack was downloaded).
    func retryTranslation() {
        guard var current = lookup else { return }
        current.translation = .loading
        lookup = current
        startTranslation(of: current.sentence)
    }

    private func startTranslation(of sentence: String) {
        lookupTask?.cancel()
        lookupTask = Task { [weak self] in
            guard let self else { return }
            if translator.packStatus == .checking { await translator.refreshStatus() }
            let result: Lookup.TranslationState
            do {
                result = .done(try await translator.translate(sentence))
            } catch TranslatorError.packNotInstalled {
                result = .needsPack
            } catch {
                result = .failed(error.localizedDescription)
            }
            guard !Task.isCancelled, lookup?.sentence == sentence else { return }
            lookup?.translation = result
        }
    }
}
