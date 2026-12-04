import Foundation

/// Spelling hits that are really addresses, code or acronyms.
enum SpellingNoise {
    /// Words not worth underlining: URLs, e-mail addresses, @mentions, #tags, paths,
    /// words with digits or underscores, camelCase, ALL-CAPS up to 6 letters.
    static func isNoise(_ word: String) -> Bool {
        let core = trimmed(word)
        return isAddress(core)
            || core.contains("/")
            || core.contains(where: \.isNumber)
            || isCamelCase(core)
            || isShortCapitals(core)
    }

    /// The checker often flags only part of an address or tag ("tset" in "#tset"),
    /// so the surrounding run of non-space characters is looked at too.
    static func isNoise(_ span: TextSpan, in text: String) -> Bool {
        guard let word = TextEdits.substring(text, span) else { return false }
        return isNoise(word) || isAddress(trimmed(token(around: span, in: text as NSString)))
    }

    /// URLs, e-mail addresses, @mentions, #tags, paths, domains, file names and identifiers.
    private static func isAddress(_ word: String) -> Bool {
        if word.contains("://") || word.contains("@") || word.contains("\\") || word.contains("_") {
            return true
        }
        if ["#", "/", "~/", "./", "../", "www."].contains(where: word.hasPrefix) { return true }
        // example.com, notes.txt, www.example.com/page
        let host = word.prefix { $0 != "/" }
        return host.wholeMatch(of: /[\p{L}\p{N}\-]+(\.[\p{L}\p{N}\-]+)*\.\p{L}{2,}/) != nil
    }

    private static func isCamelCase(_ word: String) -> Bool {
        zip(word, word.dropFirst()).contains { $0.isLowercase && $1.isUppercase }
    }

    private static func isShortCapitals(_ word: String) -> Bool {
        (1...6).contains(word.count) && word.allSatisfy(\.isUppercase)
    }

    /// Drops the punctuation around a word, keeping the leading marks that identify noise.
    private static func trimmed(_ word: String) -> String {
        var core = Substring(word)
        while let first = core.first, "([{<\"'\u{201C}\u{2018}".contains(first) { core.removeFirst() }
        while let last = core.last, ".,;:!?)]}>\"'\u{201D}\u{2019}\u{2026}".contains(last) { core.removeLast() }
        return String(core)
    }

    private static func token(around span: TextSpan, in text: NSString) -> String {
        let spaces = CharacterSet.whitespacesAndNewlines
        let before = text.rangeOfCharacter(from: spaces, options: .backwards,
                                           range: NSRange(location: 0, length: span.location))
        let after = text.rangeOfCharacter(from: spaces, range: NSRange(location: span.end,
                                                                      length: text.length - span.end))
        let start = before.location == NSNotFound ? 0 : NSMaxRange(before)
        let end = after.location == NSNotFound ? text.length : after.location
        return text.substring(with: NSRange(location: start, length: end - start))
    }
}
