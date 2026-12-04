import Foundation
import Testing
@testable import UltraMacCore

struct LineStoreTests {
    private func temp() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("linestore-\(UUID().uuidString)", isDirectory: true)
    }

    private func entry(_ path: String, at seconds: Double) -> LineQueue.Entry {
        LineQueue.Entry(id: UUID(), url: URL(fileURLWithPath: path), hungAt: Date(timeIntervalSince1970: seconds))
    }

    @Test func testLineSurvivesASaveAndLoad() throws {
        let folder = temp()
        let url = folder.appendingPathComponent("clothesline.json")
        let shot = folder.appendingPathComponent("shot.png")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([1]).write(to: shot)
        let original = [entry(shot.path, at: 1)]
        try LineStore.save(original, to: url)

        let loaded = LineStore.load(from: url)
        #expect(loaded.map(\.id) == original.map(\.id))
        #expect(loaded.map(\.url.path) == [shot.path])
    }

    @Test func testMissingFilesAreNotRestored() throws {
        let folder = temp()
        let url = folder.appendingPathComponent("clothesline.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try LineStore.save([entry("/nowhere/gone.png", at: 1)], to: url)
        #expect(LineStore.load(from: url).isEmpty)
    }

    @Test func testSavedOrderIsOldestFirst() throws {
        let folder = temp()
        let url = folder.appendingPathComponent("clothesline.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let a = folder.appendingPathComponent("a.png"), b = folder.appendingPathComponent("b.png")
        try Data([1]).write(to: a)
        try Data([2]).write(to: b)
        try LineStore.save([entry(b.path, at: 20), entry(a.path, at: 10)], to: url)
        #expect(LineStore.load(from: url).map(\.url.lastPathComponent) == ["a.png", "b.png"])
    }

    @Test func testArchivedCardStaysGoneAfterASave() throws {
        let folder = temp()
        let url = folder.appendingPathComponent("clothesline.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shot = folder.appendingPathComponent("shot.png")
        try Data([1]).write(to: shot)
        let kept = entry(shot.path, at: 1)
        try LineStore.save([kept], to: url)
        // The card is archived: the saved line no longer has it.
        try LineStore.save([], to: url)
        #expect(LineStore.load(from: url).isEmpty)
    }

    @Test func testRestoredLineRespectsCapacity() {
        let entries = (0..<5).map { entry("/tmp/\($0).png", at: Double($0)) }
        let queue = LineQueue(capacity: 3, entries: entries)
        #expect(queue.entries.count == 3)
        #expect(queue.entries.first?.url.lastPathComponent == "2.png")
    }
}
