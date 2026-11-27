import XCTest
@testable import ClaudeReader

final class SentenceExtractorTests: XCTestCase {
    private let paragraph = "Git stores snapshots, not differences. Each commit points to a tree. Branches are just movable pointers to commits."

    private func offset(of needle: String, in text: String) -> Int {
        let range = text.range(of: needle)!
        return text.utf16.distance(from: text.utf16.startIndex, to: range.lowerBound.samePosition(in: text.utf16)!)
    }

    func testPartialSelectionExpandsToSentence() {
        let selection = "points to"
        let result = SentenceExtractor.sentences(
            selection: selection, context: paragraph, utf16Offset: offset(of: selection, in: paragraph)
        )
        XCTAssertEqual(result, "Each commit points to a tree.")
    }

    func testSelectionAcrossSentencesReturnsBoth() {
        let selection = "differences. Each commit"
        let result = SentenceExtractor.sentences(
            selection: selection, context: paragraph, utf16Offset: offset(of: selection, in: paragraph)
        )
        XCTAssertEqual(result, "Git stores snapshots, not differences. Each commit points to a tree.")
    }

    func testWrongOffsetFallsBackToSearch() {
        let result = SentenceExtractor.sentences(selection: "movable", context: paragraph, utf16Offset: 3)
        XCTAssertEqual(result, "Branches are just movable pointers to commits.")
    }

    func testUTF16OffsetsWithEmoji() {
        let text = "Hello 👋 world. The second sentence is here."
        let selection = "second"
        let result = SentenceExtractor.sentences(
            selection: selection, context: text, utf16Offset: offset(of: selection, in: text)
        )
        XCTAssertEqual(result, "The second sentence is here.")
    }

    func testWhitespaceIsNormalized() {
        let text = "Line one\n  continues   here. Next."
        let result = SentenceExtractor.sentences(selection: "continues", context: text, utf16Offset: offset(of: "continues", in: text))
        XCTAssertEqual(result, "Line one continues here.")
    }

    func testSingleWordDetection() {
        XCTAssertTrue(SentenceExtractor.isSingleWord("commit"))
        XCTAssertTrue(SentenceExtractor.isSingleWord(" pointers. "))
        XCTAssertTrue(SentenceExtractor.isSingleWord("well-known"))
        XCTAssertTrue(SentenceExtractor.isSingleWord("don't"))
        XCTAssertFalse(SentenceExtractor.isSingleWord("two words"))
        XCTAssertFalse(SentenceExtractor.isSingleWord("123"))
        XCTAssertFalse(SentenceExtractor.isSingleWord(""))
    }

    func testCleanWord() {
        XCTAssertEqual(SentenceExtractor.cleanWord("“pointers,”"), "pointers")
    }

    func testChineseDetection() {
        XCTAssertTrue(SentenceExtractor.isLikelyChinese("这是一个中文句子。"))
        XCTAssertFalse(SentenceExtractor.isLikelyChinese("This is an English sentence."))
    }

    func testNormalizedURL() {
        XCTAssertEqual(
            ReaderModel.normalizedURL(from: " claude.ai/artifact/abc ")?.absoluteString,
            "https://claude.ai/artifact/abc"
        )
        XCTAssertNil(ReaderModel.normalizedURL(from: "not a link"))
    }
}

final class EudicLookupURLTests: XCTestCase {
    func testLookupURLs() {
        XCTAssertEqual(ReaderModel.eudicLookupURL(for: " commit ", style: nil)?.absoluteString, "eudic://dict/commit")
        XCTAssertEqual(ReaderModel.eudicLookupURL(for: "well known", style: "lp-dict")?.absoluteString, "eudic://lp-dict/well%20known")
        XCTAssertEqual(ReaderModel.eudicLookupURL(for: "a/b?c", style: "dict")?.absoluteString, "eudic://dict/a%2Fb%3Fc")
        XCTAssertNil(ReaderModel.eudicLookupURL(for: "  ", style: nil))
    }
}
