import Foundation

/// Which part of a field to read for a live check, and which issues to underline.
public enum CheckWindow {
    /// The span of the field to read.
    /// Visible range known: the visible range; if longer than `cap`, `cap` units centred on the caret and clamped inside it.
    /// Otherwise, with length known: `cap` units centred on the caret (or from 0), clamped to the length.
    /// Nil when the length is 0, or unknown with no visible range.
    public static func span(length: Int?, visible: TextSpan?, caret: TextSpan?,
                            cap: Int = WritingLimits.liveCharacters) -> TextSpan? {
        guard cap > 0 else { return nil }
        if let length, length <= 0 { return nil }

        if let visible {
            // Keep the visible range inside the field when the field's length is known.
            var base = visible
            if let length {
                let start = min(max(visible.location, 0), length)
                let end = min(max(visible.end, 0), length)
                base = TextSpan(location: start, length: end - start)
            }
            guard base.length > 0 else { return nil }
            return window(in: base, around: caret?.location, cap: cap)
        }

        guard let length else { return nil }
        return window(in: TextSpan(location: 0, length: length), around: caret?.location, cap: cap)
    }

    /// `span` itself when it fits in `cap`; otherwise `cap` units centred on `center`
    /// (or starting at the span's start when there is no centre), kept inside `span`.
    private static func window(in span: TextSpan, around center: Int?, cap: Int) -> TextSpan {
        guard span.length > cap else { return span }
        let middle = center ?? span.location
        let start = min(max(middle - cap / 2, span.location), span.end - cap)
        return TextSpan(location: start, length: cap)
    }
}

/// Filters live-check results down to the issues that are safe to underline.
public enum IssueFilter {
    /// Ready to underline, in field coordinates:
    /// - shift every issue by `checked.location`;
    /// - drop kinds turned off in `settings`;
    /// - drop issues touching an edge of `checked` that is not the field's start or end (cut-off words);
    /// - when `typing` and the caret is zero-length, drop the issue touching the caret (the word being typed);
    /// - keep the first `limit` by location.
    public static func visible(_ issues: [WritingIssue], checked: TextSpan, fieldLength: Int?,
                               caret: TextSpan?, typing: Bool, settings: WritingSettings,
                               limit: Int = WritingLimits.maxLiveIssues) -> [WritingIssue] {
        let startIsFieldStart = checked.location <= 0
        let endIsFieldEnd = fieldLength.map { checked.end >= $0 } ?? false
        let caretOffset: Int? = {
            guard typing, let caret, caret.length == 0 else { return nil }
            return caret.location
        }()

        let kept = issues.filter { issue in
            switch issue.kind {
            case .spelling where !settings.underlineSpelling: return false
            case .grammar where !settings.underlineGrammar: return false
            default: break
            }
            // Issues are in the checked string's own coordinates (0 = the window's start).
            // A word touching a window edge that is not the field's edge may have been cut.
            if !startIsFieldStart, issue.span.location <= 0 { return false }
            if !endIsFieldEnd, issue.span.end >= checked.length { return false }
            return true
        }
        .map { issue -> WritingIssue in
            var moved = issue
            moved.span = issue.span.shifted(by: checked.location)
            moved.sentence = issue.sentence.map { $0.shifted(by: checked.location) }
            return moved
        }
        .filter { issue in
            guard let caretOffset else { return true }
            return !issue.span.touches(caretOffset)
        }

        return Array(kept.sorted { $0.span.location < $1.span.location }.prefix(limit))
    }

    /// The issue whose span the caret touches, or that equals the selection.
    public static func issue(at selection: TextSpan?, in issues: [WritingIssue]) -> WritingIssue? {
        guard let selection else { return nil }
        if selection.length == 0 {
            return issues.first { $0.span.touches(selection.location) }
        }
        return issues.first { $0.span == selection }
    }
}
