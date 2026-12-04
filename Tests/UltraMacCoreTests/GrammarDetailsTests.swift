import AppKit
import Testing
@testable import UltraMacCore

struct GrammarDetailsTests {
    private let text = "Fine. He go home." as NSString
    private let sentence = NSRange(location: 6, length: 11)

    private func issues(_ raw: [[String: Any]]) -> [WritingIssue] {
        GrammarDetails.issues(sentence: sentence, details: GrammarDetails.details(from: raw), in: text)
    }

    @Test func relativeRangeMapsToAbsolute() {
        let found = issues([[
            NSGrammarRange: NSValue(range: NSRange(location: 3, length: 2)),
            NSGrammarUserDescription: "Agreement",
            NSGrammarCorrections: ["goes"],
        ]])
        #expect(found == [WritingIssue(kind: .grammar, span: TextSpan(location: 9, length: 2), flagged: "go",
                                       message: "Agreement", suggestions: ["goes"],
                                       sentence: TextSpan(sentence))])
    }

    @Test func missingRangeIsWholeSentence() {
        let found = issues([[NSGrammarUserDescription: "Fragment"]])
        #expect(found.map(\.span) == [TextSpan(sentence)])
        #expect(found.map(\.flagged) == ["He go home."])
    }

    @Test func correctionsAreCapped() {
        let found = issues([[NSGrammarCorrections: ["a", "b", "c", "d", "e", "f", "g"]]])
        #expect(found.first?.suggestions == ["a", "b", "c", "d", "e"])
        #expect(found.first?.message == nil)
    }

    @Test func emptyDetailIsDropped() {
        #expect(issues([[:]]).isEmpty)
        #expect(issues([[NSGrammarRange: NSValue(range: NSRange(location: 0, length: 2))]]).isEmpty)
        #expect(issues([[NSGrammarUserDescription: "", NSGrammarCorrections: [String]()]]).isEmpty)
    }

    @Test(arguments: [NSRange(location: 8, length: 9), NSRange(location: NSNotFound, length: 1),
                      NSRange(location: 2, length: 0)])
    func unusableRangeIsDropped(range: NSRange) {
        #expect(issues([[NSGrammarRange: NSValue(range: range), NSGrammarUserDescription: "x"]]).isEmpty)
    }

    @Test func sentenceOutsideTextIsDropped() {
        let details = [GrammarDetails.Detail(range: nil, description: "x", corrections: [])]
        #expect(GrammarDetails.issues(sentence: NSRange(location: 10, length: 40), details: details, in: text).isEmpty)
    }
}
