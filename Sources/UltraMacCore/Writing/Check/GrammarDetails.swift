import AppKit
import Foundation

/// Reads the grammar checker's per-sentence details.
enum GrammarDetails {
    struct Detail: Sendable, Equatable {
        var range: NSRange?
        var description: String?
        var corrections: [String]
    }

    /// Turns one grammar result (sentence range plus details) into issues.
    /// Detail ranges are relative to the sentence. A missing range means the whole sentence.
    /// A detail with neither description nor corrections is dropped, as is one whose range
    /// is empty or outside the sentence.
    static func issues(sentence: NSRange, details: [Detail], in text: NSString) -> [WritingIssue] {
        guard fits(sentence, length: text.length) else { return [] }
        return details.compactMap { detail in
            let description = detail.description.flatMap { $0.isEmpty ? nil : $0 }
            guard description != nil || !detail.corrections.isEmpty else { return nil }
            let relative = detail.range ?? NSRange(location: 0, length: sentence.length)
            guard relative.length > 0, fits(relative, length: sentence.length) else { return nil }
            let span = TextSpan(location: sentence.location + relative.location, length: relative.length)
            guard let flagged = TextEdits.substring(text as String, span) else { return nil }
            return WritingIssue(kind: .grammar, span: span, flagged: flagged, message: description,
                                suggestions: Array(detail.corrections.prefix(WritingLimits.maxSuggestions)),
                                sentence: TextSpan(sentence))
        }
    }

    /// Reads NSGrammarRange / NSGrammarUserDescription / NSGrammarCorrections.
    static func details(from raw: [[String: Any]]) -> [Detail] {
        raw.map { entry in
            Detail(range: (entry[NSGrammarRange] as? NSValue)?.rangeValue,
                   description: entry[NSGrammarUserDescription] as? String,
                   corrections: entry[NSGrammarCorrections] as? [String] ?? [])
        }
    }

    private static func fits(_ range: NSRange, length: Int) -> Bool {
        range.location >= 0 && range.length >= 0 && range.location <= length
            && range.length <= length - range.location
    }
}
