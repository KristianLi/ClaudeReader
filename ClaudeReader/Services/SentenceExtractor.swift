import Foundation
import NaturalLanguage

/// Expands a raw selection to whole sentences and classifies it.
nonisolated enum SentenceExtractor {
    /// Returns the sentence(s) of `context` that intersect the selection.
    ///
    /// - Parameters:
    ///   - selection: the selected text.
    ///   - context: surrounding paragraph text that contains the selection.
    ///   - utf16Offset: where the selection starts inside `context` (UTF-16 units, as JavaScript reports).
    ///   - utf16Length: selection length inside `context`; defaults to `selection`'s own length.
    static func sentences(selection: String, context rawContext: String, utf16Offset: Int, utf16Length: Int? = nil) -> String {
        let trimmedSelection = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSelection.isEmpty else { return "" }
        // Line breaks inside a paragraph are layout, not sentence ends. Replace
        // them 1:1 with spaces so UTF-16 offsets stay valid.
        let context = String(rawContext.map { $0.isNewline || $0 == "\t" ? " " : $0 })
        let length = utf16Length ?? selection.utf16.count
        guard let selectionRange = locate(selection: selection, in: context, utf16Offset: utf16Offset, utf16Length: length) else {
            return normalizeWhitespace(trimmedSelection)
        }

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = context
        var lower: String.Index?
        var upper: String.Index?
        tokenizer.enumerateTokens(in: context.startIndex..<context.endIndex) { range, _ in
            if range.overlaps(selectionRange) || (selectionRange.isEmpty && range.contains(selectionRange.lowerBound)) {
                lower = lower.map { min($0, range.lowerBound) } ?? range.lowerBound
                upper = upper.map { max($0, range.upperBound) } ?? range.upperBound
            }
            return range.lowerBound < selectionRange.upperBound
        }
        guard let lower, let upper else { return normalizeWhitespace(trimmedSelection) }
        return normalizeWhitespace(String(context[lower..<upper]))
    }

    /// True when the selection is a single word (letters, apostrophes or hyphens only).
    static func isSingleWord(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard !trimmed.isEmpty, trimmed.count <= 40,
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              trimmed.rangeOfCharacter(from: .letters) != nil else { return false }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = trimmed
        var count = 0
        tokenizer.enumerateTokens(in: trimmed.startIndex..<trimmed.endIndex) { _, _ in
            count += 1
            return count < 2
        }
        // Hyphenated words ("well-known") tokenize as several tokens; accept them.
        return count == 1 || trimmed.contains("-") || trimmed.contains("'") || trimmed.contains("’")
    }

    /// The word itself, without surrounding punctuation.
    static func cleanWord(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols))
    }

    /// True if the text is mostly Chinese/Japanese, i.e. not worth translating to Chinese.
    static func isLikelyChinese(_ text: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage else { return false }
        return [.simplifiedChinese, .traditionalChinese, .japanese].contains(language)
    }

    // MARK: Private

    private static func locate(selection: String, in context: String, utf16Offset: Int, utf16Length: Int) -> Range<String.Index>? {
        let utf16 = context.utf16
        if utf16Offset >= 0, utf16Length > 0, utf16Offset + utf16Length <= utf16.count,
           let start = utf16.index(utf16.startIndex, offsetBy: utf16Offset, limitedBy: utf16.endIndex),
           let end = utf16.index(start, offsetBy: utf16Length, limitedBy: utf16.endIndex),
           let lower = start.samePosition(in: context),
           let upper = end.samePosition(in: context),
           matches(String(context[lower..<upper]), selection) {
            return lower..<upper
        }
        // Offsets can drift (e.g. whitespace differences); fall back to a search.
        let needle = normalizeWhitespace(selection)
        return context.range(of: needle) ?? context.range(of: selection.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Same text, ignoring whitespace differences (Selection.toString() inserts newlines).
    private static func matches(_ a: String, _ b: String) -> Bool {
        a.filter { !$0.isWhitespace } == b.filter { !$0.isWhitespace }
    }

    static func normalizeWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
