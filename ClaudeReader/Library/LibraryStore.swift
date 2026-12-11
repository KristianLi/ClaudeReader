import Foundation
import Observation

struct DocItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    /// Title read from the page; filled in automatically.
    var pageTitle: String = ""
    /// Name the user typed; overrides `pageTitle` when set.
    var customName: String?
    var addedAt = Date()
    var lastOpenedAt: Date?
    /// Local Markdown docs: security-scoped bookmark to the file, and its path for display.
    var fileBookmark: Data?
    var filePath: String?
    /// Optional bookmark to the file's folder, so relative images can load.
    var folderBookmark: Data?
    /// The sidebar folder this doc is filed in; `nil` = not in a folder.
    var folderID: UUID?

    var isLocalFile: Bool { url.scheme == MarkdownSchemeHandler.scheme }

    var displayName: String {
        if let customName, !customName.isEmpty { return customName }
        if !pageTitle.isEmpty { return pageTitle }
        return url.absoluteString
    }
}

/// A sidebar folder the user created to group docs.
struct DocFolder: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var isExpanded = true
    var createdAt = Date()
}

/// A word or sentence the user pinned to a doc.
struct SavedEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var docID: UUID
    var selection: String
    var sentence: String
    var word: String?
    var translation: String?
    var definition: String?
    var createdAt = Date()

    /// What the row shows in bold: the word, or the sentence.
    var headline: String { word ?? sentence }
}

/// An item read from claude.ai's Artifacts page.
struct ImportedArtifact: Equatable, Sendable {
    var id: String
    var title: String
    /// claude.ai's mark: `document` for Docs, `sheet`, `file`, … (nil if unknown).
    var type: String?

    var url: URL { LinkParser.canonicalURL(forArtifactID: LinkParser.normalizeID(id)) }
}

struct ScrollPosition: Codable, Equatable {
    var y: Double
    var max: Double
}

/// The local library: docs (in sidebar order), folders, saved words, reading positions.
/// Stored as one JSON file; writes are debounced and atomic.
@Observable
final class LibraryStore {
    /// All docs in sidebar order; a folder shows its docs in this same order.
    private(set) var docs: [DocItem] = []
    private(set) var folders: [DocFolder] = []
    private(set) var saved: [SavedEntry] = []
    private(set) var lastOpenedDocID: UUID?

    /// Scroll positions change constantly; kept out of observation so the UI
    /// does not re-render on every scroll.
    @ObservationIgnored private var scroll: [UUID: ScrollPosition] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let fileURL: URL?

    private struct LibraryFile: Codable {
        var version = 1
        var docs: [DocItem]
        var saved: [SavedEntry]
        var scroll: [String: ScrollPosition]
        var lastOpenedDocID: UUID?
        /// Added later; optional so older files still load.
        var folders: [DocFolder]?
    }

    /// - Parameter directory: where `library.json` lives; `nil` = Application Support/ClaudeReader.
    init(directory: URL? = nil) {
        let directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ClaudeReader", isDirectory: true)
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        fileURL = directory?.appendingPathComponent("library.json")
        load()
    }

    // MARK: Docs

    func doc(id: UUID?) -> DocItem? {
        guard let id else { return nil }
        return docs.first { $0.id == id }
    }

    func doc(matching url: URL?) -> DocItem? {
        guard let url else { return nil }
        let key = LinkParser.docKey(url)
        return docs.first { LinkParser.docKey($0.url) == key }
    }

    func contains(_ url: URL) -> Bool { doc(matching: url) != nil }

    /// Adds a doc (or returns the existing one with the same link). New docs go to the top.
    @discardableResult
    func addDoc(url: URL, title: String = "") -> DocItem {
        if let existing = doc(matching: url) {
            if existing.pageTitle.isEmpty, !title.isEmpty { setPageTitle(title, for: existing.id) }
            return doc(id: existing.id) ?? existing
        }
        let item = DocItem(url: LinkParser.canonical(url), pageTitle: title)
        docs.insert(item, at: 0)
        scheduleSave()
        return item
    }

    /// Adds several links, keeping their order, skipping ones already present.
    /// Returns how many were new.
    @discardableResult
    func addDocs(_ items: [(url: URL, title: String)]) -> Int {
        var added = 0
        for item in items.reversed() where !contains(item.url) {
            addDoc(url: item.url, title: item.title)
            added += 1
        }
        return added
    }

    /// Adds a local Markdown file (or returns the existing doc for the same path).
    @discardableResult
    func addLocalFile(_ fileURL: URL) -> DocItem? {
        let path = fileURL.standardizedFileURL.path
        if let existing = docs.first(where: { $0.filePath == path }) { return existing }
        guard let bookmark = try? fileURL.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil, relativeTo: nil
        ) else { return nil }
        let id = UUID()
        let item = DocItem(
            id: id, url: MarkdownSchemeHandler.url(for: id),
            pageTitle: fileURL.deletingPathExtension().lastPathComponent,
            fileBookmark: bookmark, filePath: path
        )
        docs.insert(item, at: 0)
        scheduleSave()
        return item
    }

    /// Points a local doc at a (moved or re-selected) file.
    func relocate(_ id: UUID, to fileURL: URL) {
        guard let index = docs.firstIndex(where: { $0.id == id }),
              let bookmark = try? fileURL.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil, relativeTo: nil
              ) else { return }
        docs[index].fileBookmark = bookmark
        docs[index].filePath = fileURL.standardizedFileURL.path
        scheduleSave()
    }

    func setFolderBookmark(_ folderURL: URL, for id: UUID) {
        guard let index = docs.firstIndex(where: { $0.id == id }),
              let bookmark = try? folderURL.bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil, relativeTo: nil
              ) else { return }
        docs[index].folderBookmark = bookmark
        scheduleSave()
    }

    /// Resolves a bookmark and starts security-scoped access (kept for the app's lifetime).
    @ObservationIgnored private var accessedURLs: [Data: URL] = [:]

    func resolveFile(for id: UUID) -> URL? {
        guard let bookmark = doc(id: id)?.fileBookmark else { return nil }
        return resolve(bookmark) { [weak self] fresh in self?.replaceBookmark(fresh, for: id, folder: false) }
    }

    func resolveFolder(for id: UUID) -> URL? {
        guard let bookmark = doc(id: id)?.folderBookmark else { return nil }
        return resolve(bookmark) { [weak self] fresh in self?.replaceBookmark(fresh, for: id, folder: true) }
    }

    private func resolve(_ bookmark: Data, refresh: (Data) -> Void) -> URL? {
        if let url = accessedURLs[bookmark] { return url }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale
        ), url.startAccessingSecurityScopedResource() else { return nil }
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            url.stopAccessingSecurityScopedResource()
            return nil
        }
        accessedURLs[bookmark] = url
        if stale, let fresh = try? url.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil, relativeTo: nil
        ) {
            accessedURLs[fresh] = url
            refresh(fresh)
        }
        return url
    }

    private func replaceBookmark(_ bookmark: Data, for id: UUID, folder: Bool) {
        guard let index = docs.firstIndex(where: { $0.id == id }) else { return }
        if folder { docs[index].folderBookmark = bookmark } else { docs[index].fileBookmark = bookmark }
        scheduleSave()
    }

    /// Adds every artifact not yet in the library (in the given order, at the top) and
    /// refreshes the page titles of those already there; custom names are kept.
    /// Writes the library to disk right away.
    @discardableResult
    func importArtifacts(_ items: [ImportedArtifact]) -> (added: Int, updated: Int) {
        var newItems: [(url: URL, title: String)] = []
        var newKeys = Set<String>()
        var updated = 0
        for item in items {
            let url = item.url
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if let existing = doc(matching: url) {
                if !title.isEmpty, existing.pageTitle != title {
                    setPageTitle(title, for: existing.id)
                    updated += 1
                }
            } else if newKeys.insert(LinkParser.docKey(url)).inserted {
                newItems.append((url: url, title: title))
            }
        }
        let added = addDocs(newItems)
        flush()
        return (added, updated)
    }

    func setPageTitle(_ title: String, for id: UUID) {
        guard let index = docs.firstIndex(where: { $0.id == id }), docs[index].pageTitle != title else { return }
        docs[index].pageTitle = title
        scheduleSave()
    }

    /// Empty or whitespace-only name restores the page title.
    func rename(_ id: UUID, to name: String) {
        guard let index = docs.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        docs[index].customName = trimmed.isEmpty ? nil : trimmed
        scheduleSave()
    }

    /// Reorders docs within one scope (a folder, or the unfiled docs when `folderID` is nil).
    /// Offsets are positions in that scope; docs elsewhere keep their places.
    func moveDocs(from source: IndexSet, to destination: Int, inFolder folderID: UUID? = nil) {
        var scoped = docs(inFolder: folderID)
        scoped.move(fromOffsets: source, toOffset: destination)
        let slots = docs.indices.filter { docs[$0].folderID == folderID }
        for (slot, doc) in zip(slots, scoped) { docs[slot] = doc }
        scheduleSave()
    }

    // MARK: Folders

    func folder(id: UUID?) -> DocFolder? {
        guard let id else { return nil }
        return folders.first { $0.id == id }
    }

    /// Docs filed in the folder, in sidebar order; `nil` = docs not in any folder.
    func docs(inFolder folderID: UUID?) -> [DocItem] {
        docs.filter { $0.folderID == folderID }
    }

    var unfiledDocs: [DocItem] { docs(inFolder: nil) }

    /// Creates a folder at the end of the folder list. A blank name uses the default name.
    @discardableResult
    func createFolder(name: String) -> DocFolder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = DocFolder(name: trimmed.isEmpty ? L10n.string("folder.defaultName") : trimmed)
        folders.append(folder)
        scheduleSave()
        return folder
    }

    /// Renames a folder; a blank name is ignored.
    func renameFolder(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = trimmed
        scheduleSave()
    }

    /// Deletes a folder. Its docs move back to the unfiled list; no doc is deleted.
    func deleteFolder(_ id: UUID) {
        folders.removeAll { $0.id == id }
        for index in docs.indices where docs[index].folderID == id {
            docs[index].folderID = nil
        }
        scheduleSave()
    }

    func moveFolders(from source: IndexSet, to destination: Int) {
        folders.move(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }

    func setExpanded(_ expanded: Bool, folder id: UUID) {
        guard let index = folders.firstIndex(where: { $0.id == id }), folders[index].isExpanded != expanded else { return }
        folders[index].isExpanded = expanded
        scheduleSave()
    }

    /// Files docs in a folder (`nil` = take them out of any folder).
    /// - Parameter scopedIndex: position among the target scope's docs; `nil` = at its end.
    func move(docIDs: [UUID], toFolder folderID: UUID?, at scopedIndex: Int? = nil) {
        guard folderID == nil || folder(id: folderID) != nil else { return }
        let ids = Set(docIDs)
        var moving = docs.filter { ids.contains($0.id) }
        guard !moving.isEmpty else { return }
        for index in moving.indices { moving[index].folderID = folderID }
        var rest = docs.filter { !ids.contains($0.id) }
        let scope = rest.indices.filter { rest[$0].folderID == folderID }
        let insertAt: Int
        if let scopedIndex, scopedIndex >= 0, scopedIndex < scope.count {
            insertAt = scope[scopedIndex]
        } else if let last = scope.last {
            insertAt = last + 1
        } else {
            insertAt = rest.count
        }
        rest.insert(contentsOf: moving, at: insertAt)
        docs = rest
        scheduleSave()
    }

    /// Deletes the doc together with its saved entries and reading position.
    func deleteDoc(_ id: UUID) {
        docs.removeAll { $0.id == id }
        saved.removeAll { $0.docID == id }
        scroll[id] = nil
        if lastOpenedDocID == id { lastOpenedDocID = nil }
        scheduleSave()
    }

    func markOpened(_ id: UUID) {
        guard let index = docs.firstIndex(where: { $0.id == id }) else { return }
        docs[index].lastOpenedAt = Date()
        lastOpenedDocID = id
        scheduleSave()
    }

    // MARK: Reading position

    func scrollPosition(for id: UUID) -> ScrollPosition? { scroll[id] }

    func setScrollPosition(_ position: ScrollPosition, for id: UUID) {
        guard docs.contains(where: { $0.id == id }), scroll[id] != position else { return }
        scroll[id] = position
        scheduleSave()
    }

    // MARK: Saved entries

    func savedEntries(for docID: UUID?) -> [SavedEntry] {
        guard let docID else { return [] }
        return saved.filter { $0.docID == docID }.sorted { $0.createdAt > $1.createdAt }
    }

    func savedCount(for docID: UUID) -> Int {
        saved.reduce(0) { $0 + ($1.docID == docID ? 1 : 0) }
    }

    func savedEntry(matching lookup: Lookup, docID: UUID) -> SavedEntry? {
        saved.first { $0.docID == docID && $0.sentence == lookup.sentence && $0.word == lookup.word }
    }

    func isSaved(_ lookup: Lookup, docID: UUID) -> Bool {
        savedEntry(matching: lookup, docID: docID) != nil
    }

    /// Saves the lookup for the doc, or removes it if it is already saved.
    /// Returns `true` if the lookup is saved afterwards.
    @discardableResult
    func toggleSave(_ lookup: Lookup, docID: UUID) -> Bool {
        if let existing = savedEntry(matching: lookup, docID: docID) {
            deleteEntry(existing.id)
            return false
        }
        guard docs.contains(where: { $0.id == docID }) else { return false }
        var translation: String?
        if case .done(let text) = lookup.translation { translation = text }
        saved.append(SavedEntry(
            docID: docID, selection: lookup.selection, sentence: lookup.sentence,
            word: lookup.word, translation: translation, definition: lookup.definition
        ))
        scheduleSave()
        return true
    }

    func deleteEntry(_ id: UUID) {
        saved.removeAll { $0.id == id }
        scheduleSave()
    }

    // MARK: Persistence

    /// Writes pending changes now (called on quit).
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        save()
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(LibraryFile.self, from: data) else {
            preserveUnreadableFile(fileURL)
            return
        }
        folders = file.folders ?? []
        let folderIDs = Set(folders.map(\.id))
        docs = file.docs.map { doc in
            var doc = doc
            // A doc filed in a folder that no longer exists goes back to the main list.
            if let id = doc.folderID, !folderIDs.contains(id) { doc.folderID = nil }
            return doc
        }
        saved = file.saved
        lastOpenedDocID = file.lastOpenedDocID
        scroll = Dictionary(uniqueKeysWithValues: file.scroll.compactMap { key, value in
            UUID(uuidString: key).map { ($0, value) }
        })
    }

    /// Keeps a library file that cannot be read (renamed with a date) so the next save
    /// cannot overwrite it; the app then starts with an empty library.
    private func preserveUnreadableFile(_ url: URL) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backup = url.deletingLastPathComponent()
            .appendingPathComponent("library.unreadable-\(formatter.string(from: Date())).json")
        try? FileManager.default.moveItem(at: url, to: backup)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func save() {
        guard let fileURL else { return }
        let file = LibraryFile(
            docs: docs, saved: saved,
            scroll: Dictionary(uniqueKeysWithValues: scroll.map { ($0.key.uuidString, $0.value) }),
            lastOpenedDocID: lastOpenedDocID,
            folders: folders
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(file) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
