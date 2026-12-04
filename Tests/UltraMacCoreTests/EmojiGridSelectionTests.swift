import Testing
@testable import UltraMacCore

struct EmojiGridSelectionTests {
    @Test func horizontalMovementAndSectionBoundaries() {
        var selection = EmojiGridSelection(sectionCounts: [4, 2], columns: 3)
        selection.move(.right)
        #expect(selection.index == 1)
        selection.select(index: 3)
        selection.move(.right)
        #expect(selection.index == 4)
        selection.move(.left)
        #expect(selection.index == 3)
        selection.select(index: 0)
        selection.move(.left)
        #expect(selection.index == 0)
    }

    @Test func verticalMovementUsesVisualRowsAndClamps() {
        var selection = EmojiGridSelection(sectionCounts: [5, 2], columns: 3)
        selection.select(index: 1)
        selection.move(.down)
        #expect(selection.index == 4)
        selection.move(.down)
        #expect(selection.index == 6)
        selection.move(.up)
        #expect(selection.index == 4)
        selection.select(index: 5)
        selection.move(.up)
        #expect(selection.index == 3)
    }

    @Test func relayoutKeepsAndClampsIndexAndSupportsEmptyGrid() {
        var selection = EmojiGridSelection(sectionCounts: [5], columns: 2)
        selection.select(index: 4)
        selection.relayout(sectionCounts: [3], columns: 4)
        #expect(selection.index == 2)
        selection.relayout(sectionCounts: [], columns: 6)
        #expect(selection.index == 0)
        selection.move(.down)
        #expect(selection.index == 0)
    }
}
