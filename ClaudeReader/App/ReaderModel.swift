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

/// A doc opened in this session (Phase 2 replaces this with a persisted list).
struct OpenedDoc: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    var title: String
}

/// App-wide state: the web view, translation, and the current lookup.
@Observable
final class ReaderModel {
    /// One instance per app: SwiftUI may evaluate `App.init` more than once.
    static let shared = ReaderModel()

    let web = WebViewModel()
    let translator = Translator()

    private(set) var lookup: Lookup?
    private(set) var openedDocs: [OpenedDoc] = []
    var linkError: String?
    /// Incremented by the "Open Link…" command to focus the link field.
    var focusLinkFieldToken = 0

    @ObservationIgnored private var lookupTask: Task<Void, Never>?

    init() {
        web.onSelection = { [weak self] payload in
            self?.handleSelection(payload)
        }
        Task { await translator.refreshStatus() }
        // Developer convenience: `ClaudeReader -openURL <link>` opens a link at launch.
        if let link = UserDefaults.standard.string(forKey: "openURL") {
            open(link: link)
        }
    }

    // MARK: Opening links

    /// Accepts a pasted Claude Doc link (with or without `https://`).
    @discardableResult
    func open(link raw: String) -> Bool {
        guard let url = Self.normalizedURL(from: raw) else {
            linkError = L10n.string("link.error.invalid")
            return false
        }
        linkError = nil
        if !openedDocs.contains(where: { $0.url == url }) {
            openedDocs.insert(OpenedDoc(url: url, title: url.absoluteString), at: 0)
        }
        web.load(url)
        return true
    }

    func open(_ doc: OpenedDoc) {
        web.load(doc.url)
    }

    /// Called when the page title changes, to label the opened-doc entry.
    func updateTitle(_ title: String, for url: URL?) {
        guard let url, !title.isEmpty,
              let index = openedDocs.firstIndex(where: { Self.sameDoc($0.url, url) }) else { return }
        openedDocs[index].title = title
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
        log.debug("Selection from \(payload.frameHost, privacy: .public): \(sentence.count) chars")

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
