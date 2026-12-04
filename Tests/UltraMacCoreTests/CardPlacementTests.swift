import AppKit
import SwiftUI
import Testing
@testable import UltraMacCore

struct CardPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let size = CGSize(width: 280, height: 120)

    private func origin(_ anchor: CGRect, on screen: CGRect? = nil) -> CGPoint {
        CardPlacement.origin(anchor: anchor, size: size, screen: screen ?? self.screen)
    }

    @Test func sitsBelowTheWord() {
        let anchor = CGRect(x: 400, y: 500, width: 50, height: 16)
        #expect(origin(anchor) == CGPoint(x: 400, y: 500 - 6 - 120))
    }

    @Test func flipsAboveAtTheBottomEdge() {
        let anchor = CGRect(x: 400, y: 40, width: 50, height: 16)
        #expect(origin(anchor) == CGPoint(x: 400, y: 56 + 6))
    }

    @Test func clampsAtTheLeftEdge() {
        let anchor = CGRect(x: -20, y: 500, width: 50, height: 16)
        #expect(origin(anchor).x == 0)
    }

    @Test func clampsAtTheRightEdge() {
        let anchor = CGRect(x: 1400, y: 500, width: 30, height: 16)
        #expect(origin(anchor).x == screen.maxX - size.width)
    }

    @Test func staysOnASecondScreenWithANegativeOrigin() {
        let second = CGRect(x: -1920, y: -300, width: 1920, height: 1080)
        let below = CGRect(x: -1000, y: 200, width: 50, height: 16)
        #expect(origin(below, on: second) == CGPoint(x: -1000, y: 74))
        let nearBottom = CGRect(x: -1930, y: -280, width: 50, height: 16)
        #expect(origin(nearBottom, on: second) == CGPoint(x: -1920, y: -258))
        let nearRight = CGRect(x: -40, y: 200, width: 30, height: 16)
        #expect(origin(nearRight, on: second).x == -280)
    }

    @Test func staysOnScreenWhenNeitherSideHasRoom() {
        let short = CGRect(x: 0, y: 0, width: 1440, height: 130)
        let anchor = CGRect(x: 100, y: 60, width: 50, height: 16)
        #expect(origin(anchor, on: short).y == 10)
    }

    @MainActor @Test func cardIsSizedToItsContent() {
        let controller = SuggestionCardController()
        let actions = SuggestionCardActions(apply: { _ in }, ignore: {}, learn: {}, neverInApp: {})
        func fitting(_ issue: WritingIssue) -> CGSize {
            controller.makeContentView(SuggestionCardContent(issue: issue, appName: "Mail"), actions: actions)
                .fittingSize
        }
        let span = TextSpan(location: 0, length: 3)
        let none = fitting(WritingIssue(kind: .spelling, span: span, flagged: "teh"))
        let many = fitting(WritingIssue(kind: .spelling, span: span, flagged: "teh",
                                        suggestions: ["the", "ten", "tea"]))
        #expect(none.width == SuggestionCardView.width)
        #expect(many.width == SuggestionCardView.width)
        #expect(none.height > 0)
        #expect(many.height > none.height)
        #expect(!controller.isVisible)
    }
}
