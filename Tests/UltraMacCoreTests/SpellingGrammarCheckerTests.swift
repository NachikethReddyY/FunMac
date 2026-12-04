import Foundation
import Testing
@testable import UltraMacCore

@MainActor
@Suite(.serialized)
struct SpellingGrammarCheckerTests {
    @Test(arguments: ["https://exmple.com/a", "www.exmple.com", "exmple.com", "nme@exmple.com", "@nachi",
                      "#tset", "/usr/loacl", "~/Documnts", "C:\\Usrs", "notes.txt", "v2", "abc123",
                      "snake_cse", "camelCse", "iPhne", "NASA", "ABCDEF", "(HTTP)."])
    func noise(word: String) {
        #expect(SpellingNoise.isNoise(word))
    }

    @Test(arguments: ["tset", "Ths", "tset.", "(tset)", "don't", "well-knwn", "ABCDEFG", "naïve", "I'm"])
    func ordinaryWords(word: String) {
        #expect(!SpellingNoise.isNoise(word))
    }

    @Test func noiseLooksAtTheSurroundingToken() {
        for text in ["see #tset now", "ask @tset now", "open https://a.com/tset now", "in /usr/tset"] {
            let range = (text as NSString).range(of: "tset")
            #expect(SpellingNoise.isNoise(TextSpan(range), in: text), "\(text)")
        }
        let plain = "a (tset), here"
        #expect(!SpellingNoise.isNoise(TextSpan((plain as NSString).range(of: "tset")), in: plain))
    }

    @Test func findsMisspellings() async {
        let text = "Ths is a tset of the checker."
        let issues = await SpellingGrammarChecker().check(text, complete: true)
        let spelling = issues.filter { $0.kind == .spelling }
        #expect(spelling.map(\.flagged) == ["Ths", "tset"])
        #expect(spelling.last?.suggestions.contains("test") == true)
        #expect(issues.allSatisfy { $0.suggestions.count <= WritingLimits.maxSuggestions })
        #expect(issues.allSatisfy { TextEdits.substring(text, $0.span) == $0.flagged })
        #expect(issues.map(\.span.location) == issues.map(\.span.location).sorted())
    }

    @Test func grammarSpansAreInBounds() async {
        let text = "He go to the the store. They was happy."
        let issues = await SpellingGrammarChecker().check(text, complete: true)
        for issue in issues where issue.kind == .grammar {
            #expect(TextEdits.substring(text, issue.span) == issue.flagged)
            #expect(issue.sentence.flatMap { TextEdits.substring(text, $0) } != nil)
        }
    }

    @Test func ignoredWordStaysIgnored() async {
        let checker = SpellingGrammarChecker()
        let text = "This is a tset."
        let issues = await checker.check(text, complete: true)
        guard let issue = issues.first(where: { $0.flagged == "tset" }) else {
            Issue.record("tset was not flagged")
            return
        }
        checker.ignore(issue, in: text)
        let again = await checker.check(text, complete: true)
        #expect(!again.contains { $0.flagged == "tset" })
    }

    @Test func restoredIgnoredWordsAreNotFlagged() async {
        let checker = SpellingGrammarChecker()
        checker.setIgnoredWords(["tset"])
        let issues = await checker.check("This is a tset.", complete: false)
        #expect(!issues.contains { $0.flagged == "tset" })
    }

    @Test func spansCountUTF16Units() async {
        let text = "👩‍👩‍👧 Hello 🎉 this is a tset."
        let issues = await SpellingGrammarChecker().check(text, complete: true)
        let issue = issues.first { $0.flagged == "tset" }
        #expect(issue?.span == TextSpan((text as NSString).range(of: "tset")))
        #expect(issue.flatMap { TextEdits.substring(text, $0.span) } == "tset")
    }

    @Test func emptyTextHasNoIssues() async {
        #expect(await SpellingGrammarChecker().check("", complete: true).isEmpty)
    }
}
