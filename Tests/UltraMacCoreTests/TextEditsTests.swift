import Foundation
import Testing
@testable import UltraMacCore

struct TextEditsTests {
    private let text = "café 👋 teh"

    private func issue(_ location: Int, _ length: Int, _ suggestions: [String] = [], sentence: TextSpan? = nil) -> WritingIssue {
        WritingIssue(kind: .spelling, span: TextSpan(location: location, length: length), flagged: "x",
                     suggestions: suggestions, sentence: sentence)
    }

    @Test func offsetsCountUTF16Units() {
        // "👋" is two units, "é" (precomposed) one.
        #expect(TextEdits.substring(text, TextSpan(location: 0, length: 4)) == "café")
        #expect(TextEdits.substring(text, TextSpan(location: 5, length: 2)) == "👋")
        #expect(TextEdits.substring(text, TextSpan(location: 8, length: 3)) == "teh")
        #expect(TextEdits.apply("the", at: TextSpan(location: 8, length: 3), in: text) == "café 👋 the")
    }

    @Test func substringRefusesToSplitAPair() {
        #expect(TextEdits.substring(text, TextSpan(location: 6, length: 1)) == nil)
        #expect(TextEdits.substring(text, TextSpan(location: 5, length: 1)) == nil)
        #expect(TextEdits.substring(text, TextSpan(location: 6, length: 0)) == nil)
        #expect(TextEdits.substring(text, TextSpan(location: 11, length: 0)) == "")
    }

    @Test func outOfRangeIsNil() {
        for span in [TextSpan(location: 9, length: 3), TextSpan(location: 12, length: 0),
                     TextSpan(location: -1, length: 1), TextSpan(location: 0, length: -1),
                     TextSpan(location: NSNotFound, length: 1)] {
            #expect(TextEdits.apply("a", at: span, in: text) == nil)
            #expect(TextEdits.substring(text, span) == nil)
        }
        #expect(TextEdits.apply("!", at: TextSpan(location: 11, length: 0), in: text) == "café 👋 teh!")
    }

    @Test func shiftDropsOverlapsAndMovesLaterIssues() {
        let shifted = TextEdits.shift(
            [issue(0, 3), issue(4, 4), issue(10, 3)], editedAt: TextSpan(location: 5, length: 3), delta: 2)
        #expect(shifted.map(\.span) == [TextSpan(location: 0, length: 3), TextSpan(location: 12, length: 3)])
    }

    @Test func insertionDropsTouchingIssues() {
        let shifted = TextEdits.shift(
            [issue(0, 2), issue(2, 3), issue(5, 2), issue(8, 2)], editedAt: TextSpan(location: 5, length: 0), delta: 1)
        #expect(shifted.map(\.span) == [TextSpan(location: 0, length: 2), TextSpan(location: 9, length: 2)])
    }

    @Test func shiftKeepsSentencesInStep() {
        let sentence = TextSpan(location: 0, length: 20)
        let shifted = TextEdits.shift(
            [issue(2, 3, sentence: sentence), issue(12, 3, sentence: sentence),
             issue(30, 3, sentence: TextSpan(location: 25, length: 10))],
            editedAt: TextSpan(location: 6, length: 2), delta: 3)
        #expect(shifted.map(\.sentence) == [
            TextSpan(location: 0, length: 23), TextSpan(location: 0, length: 23), TextSpan(location: 28, length: 10),
        ])
    }

    @Test func appliesFirstSuggestionsRightToLeft() {
        let first = issue(0, 3, ["This", "Thus"])
        let second = issue(10, 3, ["the"])
        let result = TextEdits.applyFirstSuggestions([first, second], to: "Ths 👋 is teh end")
        #expect(result.text == "This 👋 is the end")
        #expect(result.fixed == [first, second])
    }

    @Test func skipsOverlappingAndSuggestionlessIssues() {
        let overlapping = issue(0, 6, ["nope"])
        let winner = issue(4, 3, ["the"])
        let silent = issue(8, 3)
        let outside = issue(40, 3, ["no"])
        let result = TextEdits.applyFirstSuggestions([overlapping, silent, winner, outside], to: "abc teh end")
        #expect(result.text == "abc the end")
        #expect(result.fixed == [winner])
    }
}
