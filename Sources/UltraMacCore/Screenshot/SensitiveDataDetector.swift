import Foundation

/// Kinds of sensitive text the redaction tool looks for.
public enum SensitiveKind: String, Sendable, CaseIterable {
    case email
    case creditCard
    case apiKey
}

/// Finds text that should be hidden before a screenshot is shared. Patterns
/// are deliberately conservative: a false alarm only blurs a line.
public enum SensitiveDataDetector {
    private static let emailPattern = #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#
    private static let apiKeyPattern = #"(sk-[A-Za-z0-9_-]{16,}|ghp_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,})"#
    private static let cardPattern = #"\b\d{4}[ -]?\d{4}[ -]?\d{4}[ -]?\d{1,7}\b"#

    public static func kinds(in text: String) -> Set<SensitiveKind> {
        var found: Set<SensitiveKind> = []
        if matches(emailPattern, in: text) { found.insert(.email) }
        if matches(apiKeyPattern, in: text) { found.insert(.apiKey) }
        if cardNumbers(in: text).contains(where: { isValidCardNumber($0) }) { found.insert(.creditCard) }
        return found
    }

    public static func containsSensitive(_ text: String) -> Bool {
        !kinds(in: text).isEmpty
    }

    private static func matches(_ pattern: String, in text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Digit groups that look like card numbers (13 to 19 digits, with optional
    /// spaces or dashes), with the separators removed.
    private static func cardNumbers(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: cardPattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let r = Range(match.range, in: text) else { return nil }
            let digits = text[r].filter(\.isNumber)
            return (13...19).contains(digits.count) ? String(digits) : nil
        }
    }

    /// Luhn checksum, so random digit runs are not flagged as card numbers.
    static func isValidCardNumber(_ digits: String) -> Bool {
        var sum = 0
        for (index, character) in digits.reversed().enumerated() {
            guard let value = character.wholeNumberValue else { return false }
            if index % 2 == 1 {
                let doubled = value * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += value
            }
        }
        return sum % 10 == 0
    }
}
