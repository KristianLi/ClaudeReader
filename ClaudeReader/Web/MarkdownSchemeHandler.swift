import Foundation
import UniformTypeIdentifiers
import WebKit

/// Serves local Markdown docs as `reader-md://doc/<docID>/index.html`.
///
/// The doc itself is rendered to HTML on every request (so ⌘R shows edits).
/// Relative resources (images, other .md files) resolve against the file's
/// folder, when the app has access to that folder.
final class MarkdownSchemeHandler: NSObject, WKURLSchemeHandler {
    nonisolated static let scheme = "reader-md"
    nonisolated private static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]

    nonisolated static func url(for docID: UUID) -> URL {
        URL(string: "\(scheme)://doc/\(docID.uuidString)/index.html")!
    }

    nonisolated static func isMarkdownFile(_ url: URL) -> Bool {
        markdownExtensions.contains(url.pathExtension.lowercased())
    }

    /// Doc id → its file URL (with security-scoped access started), or nil if unavailable.
    var resolveFile: ((UUID) -> URL?)?
    /// Doc id → a folder the app may read for relative resources, if granted.
    var resolveFolder: ((UUID) -> URL?)?
    /// Called after a doc is rendered, with its headings (for the Contents popover).
    var onRendered: ((UUID, [MarkdownHeading]) -> Void)?

    private lazy var css: String = {
        guard let url = Bundle.main.url(forResource: "markdown", withExtension: "css") else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }()

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else { return }
        let parts = url.path().split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
        guard url.host() == "doc", let first = parts.first, let docID = UUID(uuidString: first) else {
            respond(urlSchemeTask, url: url, html: errorPage(L10n.string("markdown.error.notFound")))
            return
        }
        guard let fileURL = resolveFile?(docID) else {
            respond(urlSchemeTask, url: url, html: errorPage(L10n.string("markdown.error.fileMissing")))
            return
        }

        let rest = Array(parts.dropFirst())
        if rest.isEmpty || rest == ["index.html"] {
            serveMarkdown(fileURL, docID: docID, task: urlSchemeTask, url: url)
            return
        }

        // A relative resource next to the document.
        let folder = resolveFolder?(docID) ?? fileURL.deletingLastPathComponent()
        let target = folder.appendingPathComponent(rest.joined(separator: "/")).standardizedFileURL
        guard target.path.hasPrefix(folder.standardizedFileURL.path + "/") else {
            urlSchemeTask.didFailWithError(URLError(.noPermissionsToReadFile))
            return
        }
        if Self.isMarkdownFile(target) {
            serveMarkdown(target, docID: nil, task: urlSchemeTask, url: url)
        } else if let data = try? Data(contentsOf: target) {
            let mime = UTType(filenameExtension: target.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            respond(urlSchemeTask, url: url, data: data, mimeType: mime)
        } else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}

    private func serveMarkdown(_ fileURL: URL, docID: UUID?, task: any WKURLSchemeTask, url: URL) {
        guard let data = try? Data(contentsOf: fileURL) else {
            respond(task, url: url, html: errorPage(L10n.string("markdown.error.unreadable")))
            return
        }
        let source = String(decoding: data, as: UTF8.self)
        let rendered = MarkdownRenderer.render(source)
        let page = MarkdownRenderer.page(
            for: rendered, fallbackTitle: fileURL.deletingPathExtension().lastPathComponent, css: css
        )
        if let docID { onRendered?(docID, rendered.headings) }
        respond(task, url: url, html: page)
    }

    private func errorPage(_ message: String) -> String {
        MarkdownRenderer.errorPage(title: L10n.string("markdown.error.title"), message: message, css: css)
    }

    private func respond(_ task: any WKURLSchemeTask, url: URL, html: String) {
        respond(task, url: url, data: Data(html.utf8), mimeType: "text/html")
    }

    private func respond(_ task: any WKURLSchemeTask, url: URL, data: Data, mimeType: String) {
        let response = URLResponse(
            url: url, mimeType: mimeType, expectedContentLength: data.count,
            textEncodingName: mimeType.hasPrefix("text/") ? "utf-8" : nil
        )
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }
}
