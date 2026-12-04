import CoreGraphics
import Foundation
import Testing
@testable import UltraMacCore

struct LineQueueTests {
    private func url(_ name: String) -> URL { URL(fileURLWithPath: "/tmp/\(name).png") }

    @Test func testNewestHangsAtTheEnd() {
        var queue = LineQueue(capacity: 5)
        queue.hang(url("a"))
        queue.hang(url("b"))
        #expect(queue.entries.map(\.url.lastPathComponent) == ["a.png", "b.png"])
    }

    @Test func testSameFileIsNotHungTwice() {
        var queue = LineQueue(capacity: 5)
        #expect(queue.hang(url("a")).hung != nil)
        #expect(queue.hang(url("a")).hung == nil)
        #expect(queue.entries.count == 1)
    }

    @Test func testFullLineDropsTheOldest() {
        var queue = LineQueue(capacity: 2)
        queue.hang(url("a"))
        queue.hang(url("b"))
        let result = queue.hang(url("c"))
        #expect(result.fell.map(\.url.lastPathComponent) == ["a.png"])
        #expect(queue.entries.map(\.url.lastPathComponent) == ["b.png", "c.png"])
    }

    @Test func testTakeDownRemovesOnlyThatCard() {
        var queue = LineQueue(capacity: 5)
        queue.hang(url("a"))
        let b = queue.hang(url("b")).hung!
        queue.hang(url("c"))
        #expect(queue.takeDown(b.id) == b)
        #expect(queue.entries.map(\.url.lastPathComponent) == ["a.png", "c.png"])
        #expect(queue.takeDown(b.id) == nil)
    }

    @Test func testShrinkingCapacityLetsGoTheOldest() {
        var queue = LineQueue(capacity: 4)
        for name in ["a", "b", "c", "d"] { queue.hang(url(name)) }
        let fell = queue.setCapacity(2)
        #expect(fell.count == 2)
        #expect(queue.entries.map(\.url.lastPathComponent) == ["c.png", "d.png"])
    }

    @Test func testRenamedCardKeepsItsPlaceAndId() {
        var queue = LineQueue(capacity: 5)
        queue.hang(url("a"))
        let b = queue.hang(url("b")).hung!
        queue.hang(url("c"))
        let renamed = queue.replaceURL(from: url("b"), to: url("renamed"))
        #expect(renamed)
        #expect(queue.entries.map(\.url.lastPathComponent) == ["a.png", "renamed.png", "c.png"])
        #expect(queue.entries[1].id == b.id)
    }

    @Test func testRenamingAnUnknownFileChangesNothing() {
        var queue = LineQueue(capacity: 5)
        queue.hang(url("a"))
        let renamed = queue.replaceURL(from: url("zzz"), to: url("y"))
        #expect(!renamed)
        #expect(queue.entries.map(\.url.lastPathComponent) == ["a.png"])
    }

    @Test func testCapacityFromScreenWidth() {
        // 1440 wide, 150-point cards with 16-point gaps and 20-point margins.
        #expect(LineQueue.capacity(forWidth: 1440, cardWidth: 150, spacing: 16, margin: 20) == 8)
        #expect(LineQueue.capacity(forWidth: 100, cardWidth: 150, spacing: 16, margin: 20) == 1)
    }
}
