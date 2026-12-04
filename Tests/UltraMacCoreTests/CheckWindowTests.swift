import Testing
@testable import UltraMacCore

@Suite struct CheckWindowTests {
    @Test func visibleRangeShorterThanCapIsReadAsIs() {
        let span = CheckWindow.span(length: 10_000, visible: TextSpan(location: 100, length: 50),
                                    caret: TextSpan(location: 120, length: 0), cap: 200)
        #expect(span == TextSpan(location: 100, length: 50))
    }

    @Test func visibleRangeLongerThanCapIsCentredOnCaretNearEnd() {
        // Caret near the end of a long visible range: the window is pinned to the visible end.
        let visible = TextSpan(location: 0, length: 1_000)
        let span = CheckWindow.span(length: 5_000, visible: visible,
                                    caret: TextSpan(location: 995, length: 0), cap: 100)
        #expect(span == TextSpan(location: 900, length: 100))
    }

    @Test func visibleRangeLongerThanCapIsCentredOnCaretInTheMiddle() {
        let span = CheckWindow.span(length: 5_000, visible: TextSpan(location: 0, length: 1_000),
                                    caret: TextSpan(location: 500, length: 0), cap: 100)
        #expect(span == TextSpan(location: 450, length: 100))
    }

    @Test func noVisibleRangeWithLengthUsesWindowAroundCaret() {
        let span = CheckWindow.span(length: 1_000, visible: nil,
                                    caret: TextSpan(location: 500, length: 0), cap: 100)
        #expect(span == TextSpan(location: 450, length: 100))
    }

    @Test func noVisibleRangeWithoutCaretStartsAtZero() {
        let span = CheckWindow.span(length: 1_000, visible: nil, caret: nil, cap: 100)
        #expect(span == TextSpan(location: 0, length: 100))
    }

    @Test func shortFieldWithoutVisibleRangeIsWholeField() {
        let span = CheckWindow.span(length: 40, visible: nil,
                                    caret: TextSpan(location: 30, length: 0), cap: 100)
        #expect(span == TextSpan(location: 0, length: 40))
    }

    @Test func zeroLengthFieldGivesNil() {
        #expect(CheckWindow.span(length: 0, visible: nil, caret: nil) == nil)
        #expect(CheckWindow.span(length: 0, visible: TextSpan(location: 0, length: 0), caret: nil) == nil)
    }

    @Test func unknownLengthWithoutVisibleRangeGivesNil() {
        #expect(CheckWindow.span(length: nil, visible: nil, caret: TextSpan(location: 3, length: 0)) == nil)
    }

    @Test func unknownLengthWithVisibleRangeIsStillUsed() {
        let span = CheckWindow.span(length: nil, visible: TextSpan(location: 10, length: 30), caret: nil, cap: 100)
        #expect(span == TextSpan(location: 10, length: 30))
    }
}

@Suite struct IssueFilterTests {
    private func issue(_ location: Int, _ length: Int, kind: IssueKind = .spelling,
                       flagged: String = "x") -> WritingIssue {
        WritingIssue(kind: kind, span: TextSpan(location: location, length: length), flagged: flagged,
                     suggestions: ["fix"])
    }

    private let settings = WritingSettings()

    @Test func shiftsIssuesByCheckedLocation() {
        let result = IssueFilter.visible([issue(2, 3)], checked: TextSpan(location: 100, length: 50),
                                         fieldLength: 1_000, caret: nil, typing: false, settings: settings)
        #expect(result.map(\.span) == [TextSpan(location: 102, length: 3)])
    }

    @Test func shiftsSentenceToo() {
        var withSentence = issue(2, 3)
        withSentence.sentence = TextSpan(location: 0, length: 10)
        let result = IssueFilter.visible([withSentence], checked: TextSpan(location: 100, length: 50),
                                         fieldLength: 1_000, caret: nil, typing: false, settings: settings)
        #expect(result.first?.sentence == TextSpan(location: 100, length: 10))
    }

    @Test func dropsKindsTurnedOff() {
        var noSpelling = settings
        noSpelling.underlineSpelling = false
        let issues = [issue(1, 2, kind: .spelling), issue(10, 2, kind: .grammar)]
        let result = IssueFilter.visible(issues, checked: TextSpan(location: 0, length: 100),
                                         fieldLength: 100, caret: nil, typing: false, settings: noSpelling)
        #expect(result.map(\.kind) == [.grammar])

        var noGrammar = settings
        noGrammar.underlineGrammar = false
        let result2 = IssueFilter.visible(issues, checked: TextSpan(location: 0, length: 100),
                                          fieldLength: 100, caret: nil, typing: false, settings: noGrammar)
        #expect(result2.map(\.kind) == [.spelling])
    }

    @Test func dropsWordsCutAtAnInteriorEdge() {
        // The window starts and ends inside a longer field, so words touching either edge may be cut.
        let checked = TextSpan(location: 100, length: 50)
        let issues = [
            issue(0, 4),     // touches the start edge
            issue(20, 4),    // interior
            issue(46, 4),    // touches the end edge
        ]
        let result = IssueFilter.visible(issues, checked: checked, fieldLength: 1_000,
                                         caret: nil, typing: false, settings: settings)
        #expect(result.map(\.span) == [TextSpan(location: 120, length: 4)])
    }

    @Test func keepsEdgeWordsWhenTheEdgeIsTheFieldEdge() {
        let issues = [issue(0, 4), issue(46, 4)]
        let atStart = IssueFilter.visible(issues, checked: TextSpan(location: 0, length: 50),
                                          fieldLength: 1_000, caret: nil, typing: false, settings: settings)
        #expect(atStart.map(\.span) == [TextSpan(location: 0, length: 4)])

        let atEnd = IssueFilter.visible([issue(46, 4)], checked: TextSpan(location: 950, length: 50),
                                        fieldLength: 1_000, caret: nil, typing: false, settings: settings)
        #expect(atEnd.map(\.span) == [TextSpan(location: 996, length: 4)])
    }

    @Test func typingDropsTheWordTouchingTheCaret() {
        // Checked from 0 to the whole field; the word being typed ends at the caret (offset 10).
        let issues = [issue(2, 3), issue(6, 4)]
        let typed = IssueFilter.visible(issues, checked: TextSpan(location: 0, length: 10), fieldLength: 10,
                                        caret: TextSpan(location: 10, length: 0), typing: true, settings: settings)
        #expect(typed.map(\.span) == [TextSpan(location: 2, length: 3)])

        // Not typing: the same issue stays.
        let idle = IssueFilter.visible(issues, checked: TextSpan(location: 0, length: 10), fieldLength: 10,
                                       caret: TextSpan(location: 10, length: 0), typing: false, settings: settings)
        #expect(idle.count == 2)
    }

    @Test func typingWithSelectionDoesNotDropAnything() {
        let issues = [issue(2, 3)]
        let result = IssueFilter.visible(issues, checked: TextSpan(location: 0, length: 10), fieldLength: 10,
                                         caret: TextSpan(location: 2, length: 3), typing: true, settings: settings)
        #expect(result.count == 1)
    }

    @Test func limitKeepsTheFirstByLocation() {
        let issues = [issue(30, 2), issue(10, 2), issue(20, 2)]
        let result = IssueFilter.visible(issues, checked: TextSpan(location: 0, length: 100), fieldLength: 100,
                                         caret: nil, typing: false, settings: settings, limit: 2)
        #expect(result.map(\.span.location) == [10, 20])
    }

    @Test func issueAtCaretFindsTheTouchingIssueIncludingItsEnd() {
        let issues = [issue(5, 3, flagged: "abc"), issue(20, 2, flagged: "de")]
        // The caret sits at the end of the first issue.
        #expect(IssueFilter.issue(at: TextSpan(location: 8, length: 0), in: issues)?.flagged == "abc")
        // The caret sits at its start.
        #expect(IssueFilter.issue(at: TextSpan(location: 5, length: 0), in: issues)?.flagged == "abc")
        // Clear of both issues.
        #expect(IssueFilter.issue(at: TextSpan(location: 12, length: 0), in: issues) == nil)
    }

    @Test func issueAtSelectionMatchesOnlyAnEqualSpan() {
        let issues = [issue(5, 3, flagged: "abc")]
        #expect(IssueFilter.issue(at: TextSpan(location: 5, length: 3), in: issues)?.flagged == "abc")
        #expect(IssueFilter.issue(at: TextSpan(location: 5, length: 2), in: issues) == nil)
        #expect(IssueFilter.issue(at: nil, in: issues) == nil)
    }
}
