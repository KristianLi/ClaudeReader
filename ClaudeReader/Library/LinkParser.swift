import Foundation

/// Finds and normalizes Claude Doc links.
nonisolated enum LinkParser {
    // claude.ai/artifact/<segment>, optional scheme / www, optional ?query and #fragment after it.
    private static let artifactPattern = try! NSRegularExpression(
        pattern: #"(?:https?://)?(?:www\.)?claude\.ai/artifact/([A-Za-z0-9_-]+)"#,
        options: [.caseInsensitive]
    )
    private static let uuidPattern = try! NSRegularExpression(
        pattern: #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"#
    )

    /// Every distinct Claude Doc id in arbitrary text, in order of first appearance.
    static func artifactIDs(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        var result: [String] = []
        for match in artifactPattern.matches(in: text, range: range) {
            guard let segmentRange = Range(match.range(at: 1), in: text) else { continue }
            let id = normalizeID(String(text[segmentRange]))
            if seen.insert(id).inserted { result.append(id) }
        }
        return result
    }

    /// Links may carry a readable title before the id: `my-title-<id>`. The id is
    /// either a UUID or a 22-character token at the end of the segment.
    static func normalizeID(_ segment: String) -> String {
        let range = NSRange(segment.startIndex..., in: segment)
        if let match = uuidPattern.firstMatch(in: segment, range: range),
           let uuidRange = Range(match.range, in: segment) {
            return String(segment[uuidRange])
        }
        if segment.contains("-"), let last = segment.split(separator: "-").last, last.count == 22 {
            return String(last)
        }
        return segment
    }

    static func canonicalURL(forArtifactID id: String) -> URL {
        URL(string: "https://claude.ai/artifact/\(id)")!
    }

    /// The artifact id if `url` is a Claude Doc link.
    static func artifactID(of url: URL) -> String? {
        artifactIDs(in: url.absoluteString).first
    }

    /// Canonical form for storage: Claude Doc links lose `?org=` and `#tab`;
    /// other links lose only the fragment.
    static func canonical(_ url: URL) -> URL {
        if let id = artifactID(of: url) { return canonicalURL(forArtifactID: id) }
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.fragment = nil
        return components.url ?? url
    }

    /// Identity used to decide whether two links are the same doc.
    static func docKey(_ url: URL) -> String {
        if let id = artifactID(of: url) { return "claude:\(id)" }
        let host = url.host()?.lowercased() ?? ""
        return "\(host)\(url.path())"
    }
}
