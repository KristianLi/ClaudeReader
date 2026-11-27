import Foundation
import Markdown

/// A heading in a rendered Markdown document, for the Contents popover.
nonisolated struct MarkdownHeading: Equatable, Identifiable, Sendable {
    let level: Int
    let title: String
    /// HTML `id` of the heading element (unique within the document).
    let id: String
}

nonisolated struct RenderedMarkdown: Sendable {
    /// The `<article>` body.
    let bodyHTML: String
    /// First level-1 heading, if any.
    let title: String?
    let headings: [MarkdownHeading]
}

/// Markdown → HTML using Apple's swift-markdown parser (CommonMark + GitHub tables,
/// strikethrough and task lists). Text is HTML-escaped; raw HTML in the source is kept,
/// as Markdown allows.
nonisolated enum MarkdownRenderer {
    static func render(_ source: String) -> RenderedMarkdown {
        // Smart punctuation off: show the text exactly as written in the file.
        let document = Document(parsing: source, options: [.disableSmartOpts])
        var builder = HTMLBuilder()
        builder.visit(document)
        let title = builder.headings.first { $0.level == 1 }?.title
        return RenderedMarkdown(bodyHTML: builder.html, title: title, headings: builder.headings)
    }

    /// A complete HTML page for the reader's web view.
    static func page(for rendered: RenderedMarkdown, fallbackTitle: String, css: String) -> String {
        let title = escape(rendered.title ?? fallbackTitle)
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title)</title>
        <style>\(css)</style>
        </head>
        <body>
        <article class="markdown-body">
        \(rendered.bodyHTML)
        </article>
        </body>
        </html>
        """
    }

    /// A simple page explaining why a file can't be shown.
    static func errorPage(title: String, message: String, css: String) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <title>\(escape(title))</title><style>\(css)</style></head>
        <body><article class="markdown-body"><h1>\(escape(title))</h1><p>\(escape(message))</p></article></body></html>
        """
    }

    static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.append(character)
            }
        }
        return result
    }

    /// GitHub-style anchor: lowercase, letters/digits (any script) kept, spaces → "-".
    static func slug(_ text: String) -> String {
        var slug = ""
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                slug.unicodeScalars.append(scalar)
            } else if scalar == " " || scalar == "-" || scalar == "_" {
                if !slug.hasSuffix("-") { slug += "-" }
            }
        }
        slug = slug.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? "section" : slug
    }
}

private nonisolated struct HTMLBuilder: MarkupWalker {
    var html = ""
    var headings: [MarkdownHeading] = []
    private var usedIDs: [String: Int] = [:]
    private var columnAlignments: [Table.ColumnAlignment?] = []
    private var column = 0
    private var inTableHead = false

    private func escape(_ text: String) -> String { MarkdownRenderer.escape(text) }

    private mutating func uniqueID(for title: String) -> String {
        let base = MarkdownRenderer.slug(title)
        let count = usedIDs[base, default: 0]
        usedIDs[base] = count + 1
        return count == 0 ? base : "\(base)-\(count)"
    }

    private mutating func wrap(_ tag: String, _ markup: Markup, attributes: String = "") {
        html += "<\(tag)\(attributes)>"
        descendInto(markup)
        html += "</\(tag)>"
    }

    // MARK: Blocks

    mutating func visitHeading(_ heading: Heading) {
        let title = heading.plainText
        let id = uniqueID(for: title)
        headings.append(MarkdownHeading(level: heading.level, title: title, id: id))
        wrap("h\(heading.level)", heading, attributes: " id=\"\(escape(id))\"")
        html += "\n"
    }

    mutating func visitParagraph(_ paragraph: Paragraph) {
        // Tight list items render their paragraphs without <p>, like GitHub.
        if let item = paragraph.parent as? ListItem, let list = item.parent, isTight(list) {
            descendInto(paragraph)
        } else {
            wrap("p", paragraph)
            html += "\n"
        }
    }

    private func isTight(_ list: Markup) -> Bool {
        list.children.allSatisfy { item in item.childCount <= 1 || !(item.child(at: 1) is Paragraph) }
    }

    mutating func visitBlockQuote(_ blockQuote: BlockQuote) {
        html += "<blockquote>\n"
        descendInto(blockQuote)
        html += "</blockquote>\n"
    }

    mutating func visitCodeBlock(_ codeBlock: CodeBlock) {
        let language = codeBlock.language.map { " class=\"language-\(escape($0))\"" } ?? ""
        html += "<pre><code\(language)>\(escape(codeBlock.code))</code></pre>\n"
    }

    mutating func visitThematicBreak(_ thematicBreak: ThematicBreak) {
        html += "<hr>\n"
    }

    mutating func visitHTMLBlock(_ htmlBlock: HTMLBlock) {
        html += htmlBlock.rawHTML
    }

    mutating func visitOrderedList(_ orderedList: OrderedList) {
        let start = orderedList.startIndex != 1 ? " start=\"\(orderedList.startIndex)\"" : ""
        html += "<ol\(start)>\n"
        descendInto(orderedList)
        html += "</ol>\n"
    }

    mutating func visitUnorderedList(_ unorderedList: UnorderedList) {
        let isTaskList = unorderedList.children.contains { ($0 as? ListItem)?.checkbox != nil }
        html += isTaskList ? "<ul class=\"task-list\">\n" : "<ul>\n"
        descendInto(unorderedList)
        html += "</ul>\n"
    }

    mutating func visitListItem(_ listItem: ListItem) {
        html += "<li>"
        if let checkbox = listItem.checkbox {
            html += "<input type=\"checkbox\" disabled\(checkbox == .checked ? " checked" : "")> "
        }
        descendInto(listItem)
        html += "</li>\n"
    }

    // MARK: Tables

    mutating func visitTable(_ table: Table) {
        columnAlignments = table.columnAlignments
        html += "<table>\n"
        descendInto(table)
        html += "</table>\n"
    }

    mutating func visitTableHead(_ tableHead: Table.Head) {
        html += "<thead>\n<tr>\n"
        inTableHead = true
        column = 0
        descendInto(tableHead)
        inTableHead = false
        html += "</tr>\n</thead>\n"
    }

    mutating func visitTableBody(_ tableBody: Table.Body) {
        guard !tableBody.isEmpty else { return }
        html += "<tbody>\n"
        descendInto(tableBody)
        html += "</tbody>\n"
    }

    mutating func visitTableRow(_ tableRow: Table.Row) {
        html += "<tr>\n"
        column = 0
        descendInto(tableRow)
        html += "</tr>\n"
    }

    mutating func visitTableCell(_ tableCell: Table.Cell) {
        guard tableCell.colspan > 0, tableCell.rowspan > 0 else { return }
        let tag = inTableHead ? "th" : "td"
        var attributes = ""
        if column < columnAlignments.count, let alignment = columnAlignments[column] {
            let value: String
            switch alignment {
            case .left: value = "left"
            case .center: value = "center"
            case .right: value = "right"
            }
            attributes += " style=\"text-align: \(value)\""
        }
        if tableCell.colspan > 1 { attributes += " colspan=\"\(tableCell.colspan)\"" }
        if tableCell.rowspan > 1 { attributes += " rowspan=\"\(tableCell.rowspan)\"" }
        column += Int(tableCell.colspan)
        wrap(tag, tableCell, attributes: attributes)
        html += "\n"
    }

    // MARK: Inlines

    mutating func visitText(_ text: Text) {
        html += escape(text.string)
    }

    mutating func visitEmphasis(_ emphasis: Emphasis) { wrap("em", emphasis) }
    mutating func visitStrong(_ strong: Strong) { wrap("strong", strong) }
    mutating func visitStrikethrough(_ strikethrough: Strikethrough) { wrap("del", strikethrough) }

    mutating func visitInlineCode(_ inlineCode: InlineCode) {
        html += "<code>\(escape(inlineCode.code))</code>"
    }

    mutating func visitLink(_ link: Link) {
        let href = link.destination.map { " href=\"\(escape($0))\"" } ?? ""
        let title = link.title.map { " title=\"\(escape($0))\"" } ?? ""
        wrap("a", link, attributes: href + title)
    }

    mutating func visitImage(_ image: Image) {
        guard let source = image.source, !source.isEmpty else { return }
        let title = image.title.map { " title=\"\(escape($0))\"" } ?? ""
        html += "<img src=\"\(escape(source))\" alt=\"\(escape(image.plainText))\"\(title)>"
    }

    mutating func visitInlineHTML(_ inlineHTML: InlineHTML) {
        html += inlineHTML.rawHTML
    }

    mutating func visitSoftBreak(_ softBreak: SoftBreak) { html += "\n" }
    mutating func visitLineBreak(_ lineBreak: LineBreak) { html += "<br>\n" }

    mutating func visitSymbolLink(_ symbolLink: SymbolLink) {
        html += "<code>\(escape(symbolLink.destination ?? ""))</code>"
    }
}
