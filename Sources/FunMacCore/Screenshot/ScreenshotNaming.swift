import Foundation

/// Names screenshots as `yyyyMMdd_AppName_Short Summary.png`, the format the
/// user chose. Pure string logic, so it is tested without a screen.
public enum ScreenshotNaming {
    public static let fallbackApp = "Screen"
    public static let fallbackSummary = "Screenshot"
    private static let maxAppLength = 30
    private static let maxSummaryWords = 4
    private static let maxSummaryLength = 40

    /// `20261130_Safari_Quarterly Budget Review.png`. Empty parts fall back to a
    /// plain word so the name never has an empty slot.
    public static func fileName(date: Date, appName: String?, summary: String?, fileExtension: String, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyyMMdd"
        let app = sanitized(appName, limit: maxAppLength) ?? fallbackApp
        let words = summaryWords(summary) ?? fallbackSummary
        return "\(formatter.string(from: date))_\(app)_\(words).\(fileExtension)"
    }

    /// The summary cut to a few words and safe characters for a file name. Placeholders
    /// such as "[time]", times such as "14:05", and hyphens are removed, so the name reads
    /// as plain words.
    public static func summaryWords(_ summary: String?) -> String? {
        guard let summary else { return nil }
        var text = summary
        text = text.replacingOccurrences(of: #"\[[^\]]*\]|\([^)]*\)|\{[^}]*\}"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\b\d{1,2}[:.]\d{2}\b"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"[-_]"#, with: " ", options: .regularExpression)
        guard let cleaned = sanitized(text, limit: maxSummaryLength) else { return nil }
        let words = cleaned.split(separator: " ").prefix(maxSummaryWords)
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// Removes characters that are not allowed in file names, collapses spaces,
    /// and cuts to `limit` characters. Nil when nothing is left.
    static func sanitized(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let banned = CharacterSet(charactersIn: "/\\:*?\"<>|")
            .union(.controlCharacters).union(.newlines)
        let replaced = text.unicodeScalars.map { banned.contains($0) ? " " : String($0) }.joined()
        let collapsed = replaced.split(whereSeparator: { $0 == " " }).joined(separator: " ")
        let trimmed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: ".-_ "))
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }
}
