import Foundation

/// Edits on text addressed in UTF-16 code units.
public enum TextEdits {
    /// Nil when out of bounds or when it would split a surrogate pair.
    public static func substring(_ text: String, _ span: TextSpan) -> String? {
        let string = text as NSString
        guard fits(span, in: string), !splitsPair(span.location, in: string), !splitsPair(span.end, in: string)
        else { return nil }
        return string.substring(with: span.nsRange)
    }

    /// Nil when `span` is out of bounds.
    public static func apply(_ replacement: String, at span: TextSpan, in text: String) -> String? {
        let string = text as NSString
        guard fits(span, in: string) else { return nil }
        return string.replacingCharacters(in: span.nsRange, with: replacement)
    }

    /// After an edit at `span` that changed the length by `delta`: issues after it move,
    /// issues intersecting it (or touching it, for zero-length edits) are dropped, issues before stay.
    public static func shift(_ issues: [WritingIssue], editedAt span: TextSpan, delta: Int) -> [WritingIssue] {
        issues.compactMap { issue in
            if span.length == 0 {
                if issue.span.touches(span.location) { return nil }
            } else if issue.span.intersects(span) {
                return nil
            }
            var result = issue
            if issue.span.location >= span.end {
                result.span = issue.span.shifted(by: delta)
            } else if issue.span.end > span.location {
                return nil
            }
            result.sentence = issue.sentence.flatMap { shift($0, editedAt: span, delta: delta) }
            return result
        }
    }

    /// Applies each issue's first suggestion, right to left. Overlapping or suggestion-less issues are skipped.
    public static func applyFirstSuggestions(_ issues: [WritingIssue], to text: String)
        -> (text: String, fixed: [WritingIssue]) {
        var result = text
        var fixed: [WritingIssue] = []
        // Where the last applied fix starts; anything reaching past it overlaps.
        var boundary = Int.max
        let rightToLeft = issues.sorted {
            ($0.span.location, $0.span.end) > ($1.span.location, $1.span.end)
        }
        for issue in rightToLeft {
            guard let suggestion = issue.suggestions.first, issue.span.end <= boundary,
                  let edited = apply(suggestion, at: issue.span, in: result)
            else { continue }
            result = edited
            boundary = issue.span.location
            fixed.append(issue)
        }
        return (result, fixed.reversed())
    }

    /// A sentence around a surviving issue: moved, resized, or nil when the edit crosses its edge.
    private static func shift(_ sentence: TextSpan, editedAt span: TextSpan, delta: Int) -> TextSpan? {
        if sentence.location >= span.end { return sentence.shifted(by: delta) }
        if sentence.end <= span.location { return sentence }
        guard span.location >= sentence.location, span.end <= sentence.end else { return nil }
        return TextSpan(location: sentence.location, length: sentence.length + delta)
    }

    private static func fits(_ span: TextSpan, in string: NSString) -> Bool {
        // Subtracting avoids overflow on absurd spans such as NSNotFound.
        span.location >= 0 && span.length >= 0 && span.location <= string.length
            && span.length <= string.length - span.location
    }

    private static func splitsPair(_ offset: Int, in string: NSString) -> Bool {
        guard offset > 0, offset < string.length else { return false }
        return UTF16.isLeadSurrogate(string.character(at: offset - 1))
            && UTF16.isTrailSurrogate(string.character(at: offset))
    }
}
