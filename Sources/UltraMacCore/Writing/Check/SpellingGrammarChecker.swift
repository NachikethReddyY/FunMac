import AppKit
import os

/// Spelling and grammar through the Mac's own checker. Nothing is logged or kept
/// beyond what the person asks to ignore.
@MainActor
public final class SpellingGrammarChecker: WritingChecking {
    /// Guesses are one call per word, so only the first few issues get them.
    private static let maxGuessedIssues = 40

    private let spellChecker: NSSpellChecker
    private let timeout: Duration
    private var openTag: Int?
    /// `flagged|message` of grammar issues ignored this session.
    private var ignoredGrammar: Set<String> = []

    public init(spellChecker: NSSpellChecker = .shared, timeout: Duration = .seconds(3)) {
        self.spellChecker = spellChecker
        self.timeout = timeout
    }

    isolated deinit {
        if let openTag { spellChecker.closeSpellDocument(withTag: openTag) }
    }

    private var tag: Int {
        if let openTag { return openTag }
        let tag = NSSpellChecker.uniqueSpellDocumentTag()
        openTag = tag
        return tag
    }

    public func check(_ text: String, complete: Bool) async -> [WritingIssue] {
        guard !text.isEmpty else { return [] }
        var result: Found?
        if complete {
            // Full grammar analysis often needs about five seconds on a first run.
            result = await request(text, complete: true, timeout: timeout * 3)
        }
        // Also the fallback: quick results beat none when the full analysis takes too long.
        if result == nil { result = await request(text, complete: false, timeout: timeout) }
        guard let found = result else { return [] }
        let string = text as NSString

        var spelling: [WritingIssue] = []
        for span in found.spelling.sorted(by: { $0.location < $1.location }) {
            guard let flagged = TextEdits.substring(text, span), !SpellingNoise.isNoise(span, in: text)
            else { continue }
            var issue = WritingIssue(kind: .spelling, span: span, flagged: flagged)
            if spelling.count < Self.maxGuessedIssues {
                let guesses = spellChecker.guesses(forWordRange: span.nsRange, in: text,
                                                   language: found.language,
                                                   inSpellDocumentWithTag: tag) ?? []
                issue.suggestions = Array(guesses.prefix(WritingLimits.maxSuggestions))
            }
            spelling.append(issue)
        }

        let grammar = found.grammar
            .flatMap { GrammarDetails.issues(sentence: $0.sentence, details: $0.details, in: string) }
            .filter { !ignoredGrammar.contains(Self.ignoreKey($0)) }

        var seen: Set<TextSpan> = []
        // Spelling first, so it wins when both flag the same span.
        return (spelling + grammar).enumerated()
            .sorted {
                ($0.element.span.location, $0.element.span.end, $0.offset)
                    < ($1.element.span.location, $1.element.span.end, $1.offset)
            }
            .map(\.element)
            .filter { seen.insert($0.span).inserted }
    }

    public func ignore(_ issue: WritingIssue, in text: String) {
        switch issue.kind {
        case .spelling:
            spellChecker.ignoreWord(issue.flagged, inSpellDocumentWithTag: tag)
        case .grammar:
            ignoredGrammar.insert(Self.ignoreKey(issue))
            // Only the macOS 27 SDK declares this; older ones keep the ignore for the session.
            #if compiler(>=6.4)
            if #available(macOS 27.0, *), let sentence = issue.sentence,
               issue.span.location >= sentence.location, issue.span.end <= sentence.end,
               TextEdits.substring(text, issue.span) == issue.flagged,
               let words = TextEdits.substring(text, sentence) {
                spellChecker.ignoreGrammarRange(issue.span.shifted(by: -sentence.location).nsRange,
                                                inSentence: words, inSpellDocumentWithTag: tag)
            }
            #endif
        }
    }

    public func learn(_ word: String) {
        spellChecker.learnWord(word)
    }

    public func setIgnoredWords(_ words: [String]) {
        spellChecker.setIgnoredWords(words, inSpellDocumentWithTag: tag)
    }

    private static func ignoreKey(_ issue: WritingIssue) -> String {
        "\(issue.flagged)|\(issue.message ?? "")"
    }

    /// What the checker returned, reduced to values that may cross threads.
    private struct Found: Sendable {
        var spelling: [TextSpan] = []
        var grammar: [(sentence: NSRange, details: [GrammarDetails.Detail])] = []
        var language: String?

        init(_ results: [NSTextCheckingResult], language: String) {
            for result in results {
                if result.resultType == .spelling {
                    spelling.append(TextSpan(result.range))
                } else if result.resultType == .grammar {
                    grammar.append((result.range, GrammarDetails.details(from: result.grammarDetails ?? [])))
                }
            }
            // "und" means undetermined; nil lets the checker choose.
            self.language = language == "und" ? nil : language
        }
    }

    /// One background request; nil when it takes longer than `timeout`.
    private func request(_ text: String, complete: Bool, timeout: Duration) async -> Found? {
        var options: [NSSpellChecker.OptionKey: Any] = [:]
        #if compiler(>=6.4)
        if complete, #available(macOS 27.0, *) {
            options[.waitForAllGrammarCheckingResultsKey] = true
        }
        #endif
        let types: NSTextCheckingResult.CheckingType = [.spelling, .grammar]
        let tag = tag
        return await withCheckedContinuation { (continuation: CheckedContinuation<Found?, Never>) in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            let finish: @Sendable (Found?) -> Void = { found in
                let first = resumed.withLock { done in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(returning: found) }
            }
            let timer = Task.detached {
                // Throws when the results arrive first, leaving nothing waiting.
                try await Task.sleep(for: timeout)
                finish(nil)
            }
            // Called on an arbitrary thread, so it must not inherit the main actor.
            spellChecker.requestChecking(
                of: text, range: NSRange(location: 0, length: (text as NSString).length),
                types: types.rawValue, options: options, inSpellDocumentWithTag: tag
            ) { @Sendable _, results, orthography, _ in
                finish(Found(results, language: orthography.dominantLanguage))
                timer.cancel()
            }
        }
    }
}
