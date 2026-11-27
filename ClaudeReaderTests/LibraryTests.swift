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
final class EudicNativeBridgeTests: XCTestCase {
    func testEudicHosts() {
        XCTAssertTrue(EudicNativeBridge.isEudicHost("dict.eudic.net"))
        XCTAssertTrue(EudicNativeBridge.isEudicHost("eudic.net"))
        XCTAssertTrue(EudicNativeBridge.isEudicHost("www.frdic.com"))
        XCTAssertFalse(EudicNativeBridge.isEudicHost("noteudic.net"))
        XCTAssertFalse(EudicNativeBridge.isEudicHost("claude.ai"))
    }

    func testRepliesForLoginAndUnknownMessages() async {
        let login = await EudicNativeBridge.reply(to: ["type": "login"])
        XCTAssertEqual(login as? String, EudicNativeBridge.loginURL.absoluteString)
        let unknown = await EudicNativeBridge.reply(to: ["type": "speakLine"]) as? [String: Any]
        XCTAssertTrue(unknown?["data"] is NSNull)
    }
}
