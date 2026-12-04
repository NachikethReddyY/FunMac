import Foundation
import Testing
@testable import UltraMacCore

struct ClipboardSearchTests {
    private let now = Date(timeIntervalSince1970: 4_000_000)

    private func item(_ text: String, app: String? = nil) -> ClipboardItem {
        ClipboardItem(payload: .text(text), sourceAppBundleID: nil, sourceAppName: app,
                      createdAt: now, lastUsedAt: now)
    }

    @Test func testEmptyQueryReturnsEverythingInOrder() {
        let items = [item("b"), item("a"), item("c")]
        #expect(ClipboardSearch.filter(items, query: "").map(\.searchText) == items.map(\.searchText))
    }

    @Test func testWhitespaceOnlyQueryReturnsEverything() {
        let items = [item("one"), item("two")]
        #expect(ClipboardSearch.filter(items, query: "   ").count == 2)
    }

    @Test func testSubstringMatches() {
        let items = [item("quarterly report"), item("grocery list")]
        let found = ClipboardSearch.filter(items, query: "report")
        #expect(found.map(\.payload) == [.text("quarterly report")])
    }

    @Test func testMatchIsCaseInsensitive() {
        let items = [item("Quarterly Report")]
        #expect(ClipboardSearch.filter(items, query: "QUARTERLY").count == 1)
    }

    @Test func testSourceAppNameIsSearched() {
        let items = [item("hello", app: "Safari"), item("world", app: "Notes")]
        #expect(ClipboardSearch.filter(items, query: "safari").map(\.payload) == [.text("hello")])
    }

    @Test func testOrderOfMatchesIsPreserved() {
        let items = [item("apple 2"), item("pear"), item("apple 1")]
        #expect(ClipboardSearch.filter(items, query: "apple").map(\.payload) == [.text("apple 2"), .text("apple 1")])
    }

    @Test func testNoMatchReturnsEmpty() {
        #expect(ClipboardSearch.filter([item("a")], query: "zzz").isEmpty)
    }
}

struct ClipboardSelectionTests {
    @Test func testStartsAtTheFirstItem() {
        #expect(ClipboardSelection(count: 3).index == 0)
    }

    @Test func testMovesDownAndUp() {
        var selection = ClipboardSelection(count: 3)
        selection.moveDown()
        selection.moveDown()
        #expect(selection.index == 2)
        selection.moveUp()
        #expect(selection.index == 1)
    }

    @Test func testDoesNotMoveBeyondTheEnds() {
        var selection = ClipboardSelection(count: 2)
        selection.moveUp()
        #expect(selection.index == 0)
        selection.moveDown()
        selection.moveDown()
        selection.moveDown()
        #expect(selection.index == 1)
    }

    @Test func testClampsWhenTheListShrinks() {
        var selection = ClipboardSelection(count: 5)
        selection.moveDown()
        selection.moveDown()
        selection.moveDown()
        selection.clamp(toCount: 2)
        #expect(selection.index == 1)
    }

    @Test func testSelectIndexClampsIntoTheList() {
        var selection = ClipboardSelection(count: 3)
        selection.select(index: 2)
        #expect(selection.index == 2)
        selection.select(index: 99)
        #expect(selection.index == 2)
        selection.select(index: -4)
        #expect(selection.index == 0)
    }

    @Test func testEmptyListKeepsIndexAtZero() {
        var selection = ClipboardSelection(count: 0)
        selection.moveDown()
        selection.moveUp()
        #expect(selection.index == 0)
        #expect(selection.isEmpty)
    }

    @Test func testClampToEmptyResetsIndex() {
        var selection = ClipboardSelection(count: 3)
        selection.moveDown()
        selection.clamp(toCount: 0)
        #expect(selection.index == 0)
        #expect(selection.isEmpty)
    }
}
