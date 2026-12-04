import Foundation
import Testing
@testable import UltraMacCore

struct ClipboardStoreTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private let day: TimeInterval = 86_400

    private func tempDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipboard-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func text(_ value: String, at time: Date, app: String? = nil, pinned: Bool = false) -> ClipboardItem {
        ClipboardItem(
            payload: .text(value),
            sourceAppBundleID: nil,
            sourceAppName: app,
            createdAt: time,
            lastUsedAt: time,
            pinned: pinned
        )
    }

    private func makeStore(_ directory: URL, policy: ClipboardPolicy = ClipboardPolicy()) throws -> ClipboardStore {
        try ClipboardStore(directory: directory, policy: policy)
    }

    // MARK: round trip

    @Test func testEveryKindRoundTrips() throws {
        let dir = tempDirectory()
        let store = try makeStore(dir)
        let images = ClipboardImageStore(directory: dir.appendingPathComponent("images"))
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let fileName = try images.writePNG(png)

        let items = [
            text("plain", at: t0),
            ClipboardItem(payload: .richText(rtf: Data("{\\rtf1}".utf8), plain: "styled"),
                          sourceAppBundleID: nil, sourceAppName: nil, createdAt: t0, lastUsedAt: t0),
            ClipboardItem(payload: .image(fileName: fileName, width: 2, height: 2),
                          sourceAppBundleID: nil, sourceAppName: nil, createdAt: t0, lastUsedAt: t0),
            ClipboardItem(payload: .files([URL(fileURLWithPath: "/tmp/a.txt")]),
                          sourceAppBundleID: nil, sourceAppName: nil, createdAt: t0, lastUsedAt: t0),
        ]
        for item in items { _ = try store.add(item, now: t0) }

        let stored = try store.items()
        #expect(stored.count == 4)
        for item in items {
            #expect(stored.contains { $0.id == item.id && $0.payload == item.payload })
        }
    }

    @Test func testContentSurvivesReopen() throws {
        let dir = tempDirectory()
        let item = text("keep me", at: t0)
        do {
            let store = try makeStore(dir)
            _ = try store.add(item, now: t0)
        }
        let reopened = try makeStore(dir)
        #expect(try reopened.items().map(\.payload) == [.text("keep me")])
    }

    // MARK: duplicates

    @Test func testCopyingTheMostRecentItemAgainBumpsIt() throws {
        let store = try makeStore(tempDirectory())
        _ = try store.add(text("a", at: t0), now: t0)
        _ = try store.add(text("a", at: t0.addingTimeInterval(60)), now: t0)
        let stored = try store.items()
        #expect(stored.count == 1)
        #expect(stored[0].lastUsedAt == t0.addingTimeInterval(60))
    }

    @Test func testCopyingAnOlderItemInsertsANewRow() throws {
        let store = try makeStore(tempDirectory())
        _ = try store.add(text("a", at: t0), now: t0)
        _ = try store.add(text("b", at: t0.addingTimeInterval(1)), now: t0)
        _ = try store.add(text("a", at: t0.addingTimeInterval(2)), now: t0)
        #expect(try store.count() == 3)
    }

    // MARK: retention

    @Test func testAddTrimsToTheRetentionLimit() throws {
        let store = try makeStore(tempDirectory(), policy: ClipboardPolicy(retentionLimit: 2, retentionDays: nil))
        for index in 0..<3 {
            _ = try store.add(text("item \(index)", at: t0.addingTimeInterval(Double(index))), now: t0)
        }
        #expect(try store.count() == 2)
    }

    @Test func testAddDropsItemsOlderThanRetentionDays() throws {
        let store = try makeStore(tempDirectory(), policy: ClipboardPolicy(retentionLimit: 100, retentionDays: 14))
        let now = t0.addingTimeInterval(20 * day)
        _ = try store.add(text("stale", at: t0), now: now)
        #expect(try store.count() == 0)
    }

    @Test func testPinnedItemSurvivesTrim() throws {
        let store = try makeStore(tempDirectory(), policy: ClipboardPolicy(retentionLimit: 1, retentionDays: nil))
        let pinned = try store.add(text("pinned", at: t0), now: t0)
        try store.setPinned(id: pinned.id, true)
        _ = try store.add(text("newer", at: t0.addingTimeInterval(1)), now: t0)
        _ = try store.add(text("newest", at: t0.addingTimeInterval(2)), now: t0)
        let payloads = try store.items().map(\.payload)
        #expect(payloads.contains(.text("pinned")))
        #expect(payloads.contains(.text("newest")))
        #expect(!payloads.contains(.text("newer")))
    }

    // MARK: listing and search

    @Test func testPinnedItemsSortFirst() throws {
        let store = try makeStore(tempDirectory())
        let old = try store.add(text("old pinned", at: t0), now: t0)
        try store.setPinned(id: old.id, true)
        _ = try store.add(text("new", at: t0.addingTimeInterval(10)), now: t0)
        #expect(try store.items().first?.payload == .text("old pinned"))
    }

    @Test func testSearchMatchesContentCaseInsensitively() throws {
        let store = try makeStore(tempDirectory())
        _ = try store.add(text("Quarterly Report", at: t0), now: t0)
        _ = try store.add(text("grocery list", at: t0.addingTimeInterval(1)), now: t0)
        let found = try store.items(matching: "quarterly")
        #expect(found.map(\.payload) == [.text("Quarterly Report")])
    }

    @Test func testSearchMatchesSourceAppName() throws {
        let store = try makeStore(tempDirectory())
        _ = try store.add(text("hello", at: t0, app: "Safari"), now: t0)
        #expect(try store.items(matching: "safari").count == 1)
    }

    @Test func testSearchTreatsWildcardsAsPlainText() throws {
        let store = try makeStore(tempDirectory())
        _ = try store.add(text("100% done", at: t0), now: t0)
        _ = try store.add(text("1000 items", at: t0.addingTimeInterval(1)), now: t0)
        #expect(try store.items(matching: "100%").map(\.payload) == [.text("100% done")])
    }

    // MARK: kind and pinned filters

    private func mixedStore() throws -> ClipboardStore {
        let store = try makeStore(tempDirectory(), policy: ClipboardPolicy(retentionLimit: 100, retentionDays: nil))
        let payloads: [ClipboardPayload] = [
            .text("plain note"),
            .richText(rtf: Data("{\\rtf1}".utf8), plain: "styled note"),
            .image(fileName: "x.png", width: 2, height: 2),
            .files([URL(fileURLWithPath: "/tmp/note.txt")]),
        ]
        for (index, payload) in payloads.enumerated() {
            let time = t0.addingTimeInterval(Double(index))
            _ = try store.add(ClipboardItem(payload: payload, sourceAppBundleID: nil, sourceAppName: nil,
                                            createdAt: time, lastUsedAt: time), now: t0)
        }
        return store
    }

    @Test func testKindFilterReturnsOnlyThoseKinds() throws {
        let store = try mixedStore()
        #expect(try store.items(kinds: [.text, .richText]).map(\.kind) == [.richText, .text])
        #expect(try store.items(kinds: [.image]).map(\.kind) == [.image])
        #expect(try store.items(kinds: nil).count == 4)
        #expect(try store.items(kinds: []).isEmpty)
    }

    @Test func testKindFilterCombinesWithSearchAndAppliesBeforeTheLimit() throws {
        let store = try mixedStore()
        #expect(try store.items(matching: "note", kinds: [.file]).map(\.kind) == [.file])
        #expect(try store.items(kinds: [.text], limit: 1).map(\.kind) == [.text])
    }

    @Test func testPinnedOnlyReturnsPinnedItems() throws {
        let store = try mixedStore()
        #expect(try store.items(pinnedOnly: true).isEmpty)
        let oldest = try #require(try store.items().last)
        try store.setPinned(id: oldest.id, true)
        #expect(try store.items(pinnedOnly: true).map(\.id) == [oldest.id])
        #expect(try store.items(kinds: [.image], pinnedOnly: true).isEmpty)
    }

    // MARK: delete and clear

    @Test func testDeleteRemovesTheRow() throws {
        let store = try makeStore(tempDirectory())
        let item = try store.add(text("gone", at: t0), now: t0)
        try store.delete(id: item.id)
        #expect(try store.count() == 0)
    }

    @Test func testDeletingAnImageRemovesItsFile() throws {
        let dir = tempDirectory()
        let store = try makeStore(dir)
        let images = ClipboardImageStore(directory: dir.appendingPathComponent("images"))
        let fileName = try images.writePNG(Data([1, 2, 3]))
        let item = try store.add(
            ClipboardItem(payload: .image(fileName: fileName, width: 1, height: 1),
                          sourceAppBundleID: nil, sourceAppName: nil, createdAt: t0, lastUsedAt: t0),
            now: t0
        )
        try store.delete(id: item.id)
        #expect(!FileManager.default.fileExists(atPath: images.url(forFileName: fileName).path))
    }

    @Test func testImageFileIsKeptWhileAnotherItemStillUsesIt() throws {
        let dir = tempDirectory()
        let store = try makeStore(dir)
        let images = ClipboardImageStore(directory: dir.appendingPathComponent("images"))
        let fileName = try images.writePNG(Data([9, 9, 9]))
        let payload = ClipboardPayload.image(fileName: fileName, width: 1, height: 1)
        let first = try store.add(
            ClipboardItem(payload: payload, sourceAppBundleID: nil, sourceAppName: nil, createdAt: t0, lastUsedAt: t0),
            now: t0
        )
        _ = try store.add(text("between", at: t0.addingTimeInterval(1)), now: t0)
        _ = try store.add(
            ClipboardItem(payload: payload, sourceAppBundleID: nil, sourceAppName: nil,
                          createdAt: t0.addingTimeInterval(2), lastUsedAt: t0.addingTimeInterval(2)),
            now: t0
        )
        try store.delete(id: first.id)
        #expect(FileManager.default.fileExists(atPath: images.url(forFileName: fileName).path))
    }

    @Test func testClearKeepsPinnedItemsByDefault() throws {
        let store = try makeStore(tempDirectory())
        let pinned = try store.add(text("keep", at: t0), now: t0)
        try store.setPinned(id: pinned.id, true)
        _ = try store.add(text("drop", at: t0.addingTimeInterval(1)), now: t0)
        try store.clear()
        #expect(try store.items().map(\.payload) == [.text("keep")])
    }

    @Test func testClearIncludingPinnedRemovesEverything() throws {
        let store = try makeStore(tempDirectory())
        let pinned = try store.add(text("keep", at: t0), now: t0)
        try store.setPinned(id: pinned.id, true)
        try store.clear(includePinned: true)
        #expect(try store.count() == 0)
    }
}

struct ClipboardImageStoreTests {
    private func tempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("image-tests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func testWriteThenReadBack() throws {
        let images = ClipboardImageStore(directory: tempDirectory())
        let bytes = Data([1, 2, 3, 4])
        let name = try images.writePNG(bytes)
        #expect(name.hasSuffix(".png"))
        #expect(try images.data(forFileName: name) == bytes)
    }

    @Test func testSameBytesGiveTheSameFileName() throws {
        let images = ClipboardImageStore(directory: tempDirectory())
        let first = try images.writePNG(Data([7, 7]))
        let second = try images.writePNG(Data([7, 7]))
        #expect(first == second)
    }

    @Test func testDifferentBytesGiveDifferentFileNames() throws {
        let images = ClipboardImageStore(directory: tempDirectory())
        #expect(try images.writePNG(Data([1])) != images.writePNG(Data([2])))
    }

    @Test func testDeleteRemovesTheFile() throws {
        let images = ClipboardImageStore(directory: tempDirectory())
        let name = try images.writePNG(Data([5]))
        images.delete(fileName: name)
        #expect(!FileManager.default.fileExists(atPath: images.url(forFileName: name).path))
    }
}
