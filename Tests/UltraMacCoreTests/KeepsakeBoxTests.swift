import Foundation
import Testing
@testable import UltraMacCore

struct KeepsakeBoxTests {
    private func tempFolder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("keepsakes-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func testBoxFolderSitsBesideTheScreenshots() {
        let save = URL(fileURLWithPath: "/tmp/Shots", isDirectory: true)
        #expect(KeepsakeBox.folder(in: save).path == "/tmp/Shots/Keepsakes")
    }

    @Test func testPutMovesTheFileIntoTheBox() throws {
        let save = tempFolder()
        let file = save.appendingPathComponent("shot.png")
        try Data([1, 2, 3]).write(to: file)
        let moved = try KeepsakeBox.put(file, into: save)
        #expect(!FileManager.default.fileExists(atPath: file.path), "left the line's folder")
        #expect(FileManager.default.fileExists(atPath: moved.path))
        #expect(moved.deletingLastPathComponent().lastPathComponent == "Keepsakes")
    }

    @Test func testNameClashGetsANumberInsteadOfOverwriting() throws {
        let save = tempFolder()
        let box = KeepsakeBox.folder(in: save)
        try FileManager.default.createDirectory(at: box, withIntermediateDirectories: true)
        try Data([9]).write(to: box.appendingPathComponent("shot.png"))
        let file = save.appendingPathComponent("shot.png")
        try Data([1]).write(to: file)
        let moved = try KeepsakeBox.put(file, into: save)
        #expect(moved.lastPathComponent == "shot 2.png")
        #expect(try Data(contentsOf: box.appendingPathComponent("shot.png")) == Data([9]), "existing kept")
    }
}
