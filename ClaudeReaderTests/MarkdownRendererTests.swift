import XCTest
@testable import ClaudeReader

final class MarkdownRendererTests: XCTestCase {
    func testHeadingsGetUniqueIDsAndTitle() {
        let result = MarkdownRenderer.render("# Git Basics\n\n## Commits\n\ntext\n\n## Commits\n\n### 分支 与 合并\n")
        XCTAssertEqual(result.title, "Git Basics")
        XCTAssertEqual(result.headings.map(\.id), ["git-basics", "commits", "commits-1", "分支-与-合并"])
        XCTAssertEqual(result.headings.map(\.level), [1, 2, 2, 3])
        XCTAssertTrue(result.bodyHTML.contains(#"<h2 id="commits-1">Commits</h2>"#))
    }

    func testEscapesTextAndCode() {
        let result = MarkdownRenderer.render("a < b & \"c\"\n\n```swift\nlet x = \"<tag>\"\n```\n\n`<b>`")
        XCTAssertTrue(result.bodyHTML.contains("a &lt; b &amp; &quot;c&quot;"))
        XCTAssertTrue(result.bodyHTML.contains(#"<pre><code class="language-swift">let x = &quot;&lt;tag&gt;&quot;"#))
        XCTAssertTrue(result.bodyHTML.contains("<code>&lt;b&gt;</code>"))
    }

    func testTablesWithAlignment() {
        let result = MarkdownRenderer.render("| A | B |\n|:--|--:|\n| 1 | 2 |\n")
        XCTAssertTrue(result.bodyHTML.contains(#"<th style="text-align: left">A</th>"#))
        XCTAssertTrue(result.bodyHTML.contains(#"<td style="text-align: right">2</td>"#))
    }

    func testTaskListsLinksImagesStrikethrough() {
        let result = MarkdownRenderer.render("- [x] done\n- [ ] todo\n\n[site](https://example.com \"t\") ![alt](img/a.png) ~~old~~")
        XCTAssertTrue(result.bodyHTML.contains(#"<ul class="task-list">"#))
        XCTAssertTrue(result.bodyHTML.contains(#"<input type="checkbox" disabled checked> done"#))
        XCTAssertTrue(result.bodyHTML.contains(#"<a href="https://example.com" title="t">site</a>"#))
        XCTAssertTrue(result.bodyHTML.contains(#"<img src="img/a.png" alt="alt">"#))
        XCTAssertTrue(result.bodyHTML.contains("<del>old</del>"))
    }

    func testPageIncludesTitleAndCSS() {
        let page = MarkdownRenderer.page(for: MarkdownRenderer.render("no heading"), fallbackTitle: "notes <1>", css: "body{}")
        XCTAssertTrue(page.contains("<title>notes &lt;1&gt;</title>"))
        XCTAssertTrue(page.contains("<style>body{}</style>"))
    }

    func testSchemeURLs() {
        let id = UUID()
        XCTAssertEqual(MarkdownSchemeHandler.url(for: id).absoluteString, "reader-md://doc/\(id.uuidString)/index.html")
        XCTAssertTrue(MarkdownSchemeHandler.isMarkdownFile(URL(fileURLWithPath: "/a/b/Notes.MD")))
        XCTAssertFalse(MarkdownSchemeHandler.isMarkdownFile(URL(fileURLWithPath: "/a/b/notes.txt")))
    }
}
