import CoreServices
import Foundation

/// Definitions from the system dictionary (the dictionaries enabled in Dictionary.app).
nonisolated enum DictionaryLookup {
    static func definition(for word: String) -> String? {
        let term = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return nil }
        let range = CFRange(location: 0, length: (term as NSString).length)
        guard let unmanaged = DCSCopyTextDefinition(nil, term as CFString, range) else { return nil }
        let raw = unmanaged.takeRetainedValue() as String
        return format(raw)
    }

    /// The plain-text definition comes back as one long line; add line breaks
    /// before sense markers so it is readable in the sidebar.
    static func format(_ raw: String) -> String {
        var text = raw
        for marker in [" ▶", " •", " PHRASES", " DERIVATIVES", " ORIGIN", " 【", " ①", " ②", " ③", " ④", " ⑤"] {
            text = text.replacingOccurrences(of: marker, with: "\n" + marker.dropFirst())
        }
        // Numbered senses such as " 1 ", " 2 " (Oxford-style).
        if let regex = try? NSRegularExpression(pattern: #" (\d{1,2}) (?=\p{L})"#) {
            let range = NSRange(text.startIndex..., in: text)
            text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "\n$1 ")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
