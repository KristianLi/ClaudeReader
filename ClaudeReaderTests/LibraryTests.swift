import XCTest
@testable import ClaudeReader

final class LinkParserTests: XCTestCase {
    func testFindsLinksInArbitraryText() {
        let text = """
        Book 3: https://claude.ai/artifact/Ab3dEf6hIj9kLm2nOp5qRs
        also claude.ai/artifact/Zy8xWv7uTs6rQp5oNm4lKj?org=0a1b2c3d-4e5f and
        https://claude.ai/artifact/Ab3dEf6hIj9kLm2nOp5qRs#1f2e3d4c-5b6a (duplicate)
        not a doc: https://example.com/artifact/abc
        """
        XCTAssertEqual(LinkParser.artifactIDs(in: text), ["Ab3dEf6hIj9kLm2nOp5qRs", "Zy8xWv7uTs6rQp5oNm4lKj"])
    }

    func testTitlePrefixAndUUIDIDs() {
        XCTAssertEqual(LinkParser.normalizeID("my-notes-Ab3dEf6hIj9kLm2nOp5qRs"), "Ab3dEf6hIj9kLm2nOp5qRs")
        XCTAssertEqual(
            LinkParser.normalizeID("3f2a9c1e-5b7d-4e8a-9c21-7d4e5f6a8b90"), "3f2a9c1e-5b7d-4e8a-9c21-7d4e5f6a8b90"
        )
        XCTAssertEqual(LinkParser.normalizeID("Ab3dEf6hIj9kLm2nOp5qRs"), "Ab3dEf6hIj9kLm2nOp5qRs")
    }

    func testCanonicalDropsOrgAndFragment() {
        let url = URL(string: "https://claude.ai/artifact/Ab3dEf6hIj9kLm2nOp5qRs?org=x#tab")!
        XCTAssertEqual(LinkParser.canonical(url).absoluteString, "https://claude.ai/artifact/Ab3dEf6hIj9kLm2nOp5qRs")
        let other = URL(string: "https://example.com/page?q=1#section")!
        XCTAssertEqual(LinkParser.canonical(other).absoluteString, "https://example.com/page?q=1")
    }

    func testDocKeyMatchesVariants() {
        let a = URL(string: "https://claude.ai/artifact/Ab3dEf6hIj9kLm2nOp5qRs")!
        let b = URL(string: "https://claude.ai/artifact/Ab3dEf6hIj9kLm2nOp5qRs?org=x#1f2e3d4c-5b6a")!
        XCTAssertEqual(LinkParser.docKey(a), LinkParser.docKey(b))
    }
}

@MainActor
final class LibraryStoreTests: XCTestCase {
    nonisolated(unsafe) private var directory: URL!

    override nonisolated func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override nonisolated func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private let docURL = URL(string: "https://claude.ai/artifact/Ab3dEf6hIj9kLm2nOp5qRs")!
    private let otherURL = URL(string: "https://claude.ai/artifact/Zy8xWv7uTs6rQp5oNm4lKj")!

    private func lookup(word: String? = "commit") -> Lookup {
        Lookup(selection: word ?? "points to", sentence: "Each commit points to a tree.",
               word: word, definition: word == nil ? nil : "an entry", translation: .done("每个提交指向一棵树。"))
    }

    func testAddDedupesVariantsAndInsertsAtTop() {
        let store = LibraryStore(directory: directory)
        let first = store.addDoc(url: docURL)
        let again = store.addDoc(url: URL(string: docURL.absoluteString + "?org=abc#tab")!)
        XCTAssertEqual(first.id, again.id)
        store.addDoc(url: otherURL)
        XCTAssertEqual(store.docs.map(\.url), [otherURL, docURL])
    }

    func testAddDocsKeepsOrderAndCountsNew() {
        let store = LibraryStore(directory: directory)
        store.addDoc(url: docURL)
        let added = store.addDocs([(url: otherURL, title: "B"), (url: docURL, title: "A")])
        XCTAssertEqual(added, 1)
        XCTAssertEqual(store.docs.first?.displayName, "B")
    }

    func testRenameAndRestore() {
        let store = LibraryStore(directory: directory)
        let doc = store.addDoc(url: docURL, title: "Git and GitHub")
        store.rename(doc.id, to: "  My Git notes ")
        XCTAssertEqual(store.doc(id: doc.id)?.displayName, "My Git notes")
        store.rename(doc.id, to: "   ")
        XCTAssertEqual(store.doc(id: doc.id)?.displayName, "Git and GitHub")
    }

    func testMove() {
        let store = LibraryStore(directory: directory)
        store.addDoc(url: docURL)
        store.addDoc(url: otherURL)
        store.moveDocs(from: IndexSet(integer: 0), to: 2)
        XCTAssertEqual(store.docs.map(\.url), [docURL, otherURL])
    }

    func testToggleSaveIsPerDoc() {
        let store = LibraryStore(directory: directory)
        let doc = store.addDoc(url: docURL)
        let other = store.addDoc(url: otherURL)
        XCTAssertTrue(store.toggleSave(lookup(), docID: doc.id))
        XCTAssertTrue(store.isSaved(lookup(), docID: doc.id))
        XCTAssertFalse(store.isSaved(lookup(), docID: other.id))
        XCTAssertEqual(store.savedEntries(for: doc.id).first?.translation, "每个提交指向一棵树。")
        // A sentence selection is a different entry from the word.
        XCTAssertTrue(store.toggleSave(lookup(word: nil), docID: doc.id))
        XCTAssertEqual(store.savedCount(for: doc.id), 2)
        // Toggling again removes it.
        XCTAssertFalse(store.toggleSave(lookup(), docID: doc.id))
        XCTAssertEqual(store.savedCount(for: doc.id), 1)
    }

    func testDeleteDocRemovesSavedEntriesAndPosition() {
        let store = LibraryStore(directory: directory)
        let doc = store.addDoc(url: docURL)
        store.toggleSave(lookup(), docID: doc.id)
        store.setScrollPosition(ScrollPosition(y: 500, max: 2000), for: doc.id)
        store.deleteDoc(doc.id)
        XCTAssertTrue(store.docs.isEmpty)
        XCTAssertTrue(store.saved.isEmpty)
        XCTAssertNil(store.scrollPosition(for: doc.id))
    }

    func testPersistsAcrossReload() {
        let store = LibraryStore(directory: directory)
        let doc = store.addDoc(url: docURL, title: "Git and GitHub")
        store.rename(doc.id, to: "Git")
        store.toggleSave(lookup(), docID: doc.id)
        store.setScrollPosition(ScrollPosition(y: 1234, max: 5000), for: doc.id)
        store.markOpened(doc.id)
        store.flush()

        let reloaded = LibraryStore(directory: directory)
        XCTAssertEqual(reloaded.docs.count, 1)
        XCTAssertEqual(reloaded.docs.first?.displayName, "Git")
        XCTAssertEqual(reloaded.lastOpenedDocID, doc.id)
        XCTAssertEqual(reloaded.scrollPosition(for: doc.id), ScrollPosition(y: 1234, max: 5000))
        XCTAssertTrue(reloaded.isSaved(lookup(), docID: doc.id))
    }
}

@MainActor
final class ArtifactImportTests: XCTestCase {
    nonisolated(unsafe) private var directory: URL!

    override nonisolated func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override nonisolated func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private let items = [
        ImportedArtifact(id: "Aa1Bb2Cc3Dd4Ee5Ff6Gg7H", title: "Course notes", type: "document"),
        ImportedArtifact(id: "Hh8Ii9Jj0Kk1Ll2Mm3Nn4O", title: "Budget", type: "sheet"),
        ImportedArtifact(id: "Pp5Qq6Rr7Ss8Tt9Uu0Vv1W", title: "Diagram", type: nil),
    ]

    func testImportAddsAllInPageOrderAndPersists() {
        let store = LibraryStore(directory: directory)
        let result = store.importArtifacts(items)
        XCTAssertEqual(result.added, 3)
        XCTAssertEqual(result.updated, 0)
        XCTAssertEqual(store.docs.map(\.displayName), ["Course notes", "Budget", "Diagram"])
        XCTAssertEqual(store.docs.first?.url.absoluteString, "https://claude.ai/artifact/Aa1Bb2Cc3Dd4Ee5Ff6Gg7H")

        // Written to disk immediately: a fresh store sees everything.
        let reloaded = LibraryStore(directory: directory)
        XCTAssertEqual(reloaded.docs.map(\.displayName), ["Course notes", "Budget", "Diagram"])
    }

    func testReimportSkipsExistingRefreshesTitlesKeepsCustomNames() {
        let store = LibraryStore(directory: directory)
        // Already in the library through a link variant, renamed by the user.
        let existing = store.addDoc(url: URL(string: "https://claude.ai/artifact/Hh8Ii9Jj0Kk1Ll2Mm3Nn4O?org=x#tab")!)
        store.rename(existing.id, to: "My budget")

        let result = store.importArtifacts(items)
        XCTAssertEqual(result.added, 2)
        XCTAssertEqual(result.updated, 1)
        XCTAssertEqual(store.docs.count, 3)
        XCTAssertEqual(store.doc(id: existing.id)?.pageTitle, "Budget")
        XCTAssertEqual(store.doc(id: existing.id)?.displayName, "My budget")

        let again = store.importArtifacts(items)
        XCTAssertEqual(again.added, 0)
        XCTAssertEqual(again.updated, 0)
    }

    func testDuplicateItemsOnPageAreAddedOnce() {
        let store = LibraryStore(directory: directory)
        let result = store.importArtifacts(items + [items[0]])
        XCTAssertEqual(result.added, 3)
    }

    func testOnlyClaudeDocLinksAreAddedToLibrary() {
        XCTAssertTrue(ReaderModel.shouldAddToLibrary(URL(string: "https://claude.ai/artifact/Aa1Bb2Cc3Dd4Ee5Ff6Gg7H")!))
        XCTAssertFalse(ReaderModel.shouldAddToLibrary(URL(string: "https://claude.ai/artifacts")!))
        XCTAssertFalse(ReaderModel.shouldAddToLibrary(URL(string: "https://claude.ai/login")!))
        XCTAssertFalse(ReaderModel.shouldAddToLibrary(URL(string: "https://claude.ai/chat/1234")!))
        XCTAssertTrue(ReaderModel.shouldAddToLibrary(URL(string: "https://example.com/notes")!))
    }
}

@MainActor
final class FolderTests: XCTestCase {
    nonisolated(unsafe) private var directory: URL!

    override nonisolated func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override nonisolated func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    /// A store with docs A, B, C, D (in that sidebar order).
    private func makeStore() -> (LibraryStore, [DocItem]) {
        let store = LibraryStore(directory: directory)
        let ids = ["Aa1Bb2Cc3Dd4Ee5Ff6Gg7H", "Hh8Ii9Jj0Kk1Ll2Mm3Nn4O", "Pp5Qq6Rr7Ss8Tt9Uu0Vv1W", "Xx2Yy3Zz4Aa5Bb6Cc7Dd8E"]
        store.importArtifacts(zip(ids, ["A", "B", "C", "D"]).map { ImportedArtifact(id: $0, title: $1, type: "document") })
        return (store, store.docs)
    }

    func testCreateRenameAndDefaultName() {
        let (store, _) = makeStore()
        let folder = store.createFolder(name: "  Study  ")
        XCTAssertEqual(store.folders.map(\.name), ["Study"])
        store.renameFolder(folder.id, to: "Courses")
        store.renameFolder(folder.id, to: "   ")
        XCTAssertEqual(store.folder(id: folder.id)?.name, "Courses")
        let unnamed = store.createFolder(name: "")
        XCTAssertFalse(unnamed.name.isEmpty)
    }

    func testMoveIntoAndOutOfFolderKeepsOrder() {
        let (store, docs) = makeStore()
        let folder = store.createFolder(name: "Study")
        store.move(docIDs: [docs[2].id, docs[0].id], toFolder: folder.id)
        XCTAssertEqual(store.docs(inFolder: folder.id).map(\.displayName), ["A", "C"])
        XCTAssertEqual(store.unfiledDocs.map(\.displayName), ["B", "D"])

        // Insert at a position inside the folder.
        store.move(docIDs: [docs[3].id], toFolder: folder.id, at: 1)
        XCTAssertEqual(store.docs(inFolder: folder.id).map(\.displayName), ["A", "D", "C"])

        store.move(docIDs: [docs[0].id], toFolder: nil)
        XCTAssertEqual(store.docs(inFolder: folder.id).map(\.displayName), ["D", "C"])
        XCTAssertEqual(store.unfiledDocs.map(\.displayName), ["B", "A"])
        XCTAssertEqual(store.docs.count, 4)
    }

    func testReorderInsideFolderLeavesOthersInPlace() {
        let (store, docs) = makeStore()
        let folder = store.createFolder(name: "Study")
        store.move(docIDs: [docs[1].id, docs[3].id], toFolder: folder.id)  // folder: B, D; unfiled: A, C
        store.moveDocs(from: IndexSet(integer: 1), to: 0, inFolder: folder.id)
        XCTAssertEqual(store.docs(inFolder: folder.id).map(\.displayName), ["D", "B"])
        XCTAssertEqual(store.unfiledDocs.map(\.displayName), ["A", "C"])
        store.moveDocs(from: IndexSet(integer: 0), to: 2, inFolder: nil)
        XCTAssertEqual(store.unfiledDocs.map(\.displayName), ["C", "A"])
        XCTAssertEqual(store.docs(inFolder: folder.id).map(\.displayName), ["D", "B"])
    }

    func testDeleteFolderKeepsDocs() {
        let (store, docs) = makeStore()
        let folder = store.createFolder(name: "Study")
        store.move(docIDs: [docs[0].id, docs[1].id], toFolder: folder.id)
        store.deleteFolder(folder.id)
        XCTAssertTrue(store.folders.isEmpty)
        XCTAssertEqual(store.docs.count, 4)
        XCTAssertTrue(store.docs.allSatisfy { $0.folderID == nil })
    }

    func testFoldersPersistAcrossReload() {
        let (store, docs) = makeStore()
        let first = store.createFolder(name: "First")
        let second = store.createFolder(name: "Second")
        store.move(docIDs: [docs[2].id], toFolder: second.id)
        store.setExpanded(false, folder: second.id)
        store.moveFolders(from: IndexSet(integer: 1), to: 0)
        store.flush()

        let reloaded = LibraryStore(directory: directory)
        XCTAssertEqual(reloaded.folders.map(\.name), ["Second", "First"])
        XCTAssertEqual(reloaded.folder(id: second.id)?.isExpanded, false)
        XCTAssertEqual(reloaded.folder(id: first.id)?.isExpanded, true)
        XCTAssertEqual(reloaded.docs(inFolder: second.id).map(\.displayName), ["C"])
    }

    func testOldLibraryWithoutFoldersStillLoads() throws {
        let json = """
        {"version":1,"lastOpenedDocID":null,"saved":[],"scroll":{},
         "docs":[{"id":"11111111-2222-3333-4444-555555555555","url":"https://claude.ai/artifact/Aa1Bb2Cc3Dd4Ee5Ff6Gg7H",
                  "pageTitle":"Old doc","addedAt":"2026-11-27T00:00:00Z"}]}
        """
        try Data(json.utf8).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        XCTAssertEqual(store.docs.map(\.displayName), ["Old doc"])
        XCTAssertTrue(store.folders.isEmpty)
        XCTAssertNil(store.docs.first?.folderID)
    }

    func testDocInMissingFolderReturnsToMainList() throws {
        let json = """
        {"version":1,"saved":[],"scroll":{},"folders":[],
         "docs":[{"id":"11111111-2222-3333-4444-555555555555","url":"https://claude.ai/artifact/Aa1Bb2Cc3Dd4Ee5Ff6Gg7H",
                  "pageTitle":"Orphan","addedAt":"2026-11-27T00:00:00Z","folderID":"99999999-8888-7777-6666-555555555555"}]}
        """
        try Data(json.utf8).write(to: directory.appendingPathComponent("library.json"))
        let store = LibraryStore(directory: directory)
        XCTAssertNil(store.docs.first?.folderID)
        XCTAssertEqual(store.unfiledDocs.count, 1)
    }

    func testUnreadableLibraryIsPreservedNotOverwritten() throws {
        let file = directory.appendingPathComponent("library.json")
        try Data("{ this is not json".utf8).write(to: file)
        let store = LibraryStore(directory: directory)
        XCTAssertTrue(store.docs.isEmpty)
        let backups = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("library.unreadable-") }
        XCTAssertEqual(backups.count, 1)
        let kept = try String(contentsOf: directory.appendingPathComponent(backups[0]), encoding: .utf8)
        XCTAssertEqual(kept, "{ this is not json")
    }
}
