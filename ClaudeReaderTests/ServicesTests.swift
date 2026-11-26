import XCTest
@testable import ClaudeReader

/// Integration tests against the real system frameworks. They are skipped when
/// the machine lacks the required language pack.
final class ServicesTests: XCTestCase {
    @MainActor
    func testTranslatesWithoutUIWhenPackInstalled() async throws {
        let translator = Translator()
        await translator.refreshStatus()
        try XCTSkipUnless(translator.packStatus == .installed, "en→zh-Hans language pack not installed")

        let result = try await translator.translate("Each commit points to a tree.")
        XCTAssertFalse(result.isEmpty)
        XCTAssertTrue(SentenceExtractor.isLikelyChinese(result), "Expected Chinese, got: \(result)")
        // Second call is served from the cache.
        XCTAssertEqual(translator.cachedTranslation(for: "Each commit points to a tree."), result)
    }

    func testDictionaryReturnsDefinition() {
        let definition = DictionaryLookup.definition(for: "commit")
        XCTAssertNotNil(definition)
        XCTAssertFalse(definition?.isEmpty ?? true)
    }
}
