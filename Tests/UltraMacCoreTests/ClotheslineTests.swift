import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import UltraMacCore

/// Helpers that check the watcher against real file bytes.
private func writeFile(_ bytes: [UInt8], named name: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(name)")
    try Data(bytes).write(to: url)
    return url
}

struct ClotheslineWatcherTests {
    // A PNG ends with the IEND chunk and its CRC.
    private let whole = [UInt8](repeating: 0x11, count: 40) + [0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]

    @Test func testFinishedPNGIsWhole() throws {
        let url = try writeFile(whole, named: "shot.png")
        #expect(ClotheslineWatcher.isWhole(url, size: whole.count, before: nil))
    }

    @Test func testCutOffPNGIsNotWhole() throws {
        let cut = Array(whole.prefix(20))
        let url = try writeFile(cut, named: "cut.png")
        #expect(!ClotheslineWatcher.isWhole(url, size: cut.count, before: nil))
    }

    @Test func testJPEGNeedsItsEndMarker() throws {
        let done = [UInt8](repeating: 0x22, count: 30) + [0xFF, 0xD9]
        let url = try writeFile(done, named: "photo.jpg")
        #expect(ClotheslineWatcher.isWhole(url, size: done.count, before: nil))
        let partial = [UInt8](repeating: 0x22, count: 30)
        let partialURL = try writeFile(partial, named: "partial.jpg")
        #expect(!ClotheslineWatcher.isWhole(partialURL, size: partial.count, before: nil))
    }

    @Test func testUnknownTypeIsWholeOnceItStopsGrowing() throws {
        let bytes: [UInt8] = [1, 2, 3]
        let url = try writeFile(bytes, named: "thing.tiff")
        #expect(ClotheslineWatcher.isWhole(url, size: 3, before: 3))
        #expect(!ClotheslineWatcher.isWhole(url, size: 3, before: 2))
    }

    @Test func testRecordingsAreNotCandidates() {
        #expect(clotheslineIsRecording(URL(fileURLWithPath: "/tmp/Screen Recording.mov")))
        #expect(!clotheslineIsRecording(URL(fileURLWithPath: "/tmp/shot.png")))
    }
}

@MainActor
struct ClotheslineGeometryTests {
    @Test func testCardFrameConvertsToScreenCoordinates() {
        // A panel at the top of a 1000-point-tall screen, 200 points tall.
        let panel = CGRect(x: 0, y: 800, width: 1000, height: 200)
        // A card 10 points from the top of the strip, 100 points tall.
        let card = CGRect(x: 50, y: 10, width: 150, height: 100)
        let screen = ClotheslineController.screenRect(card, in: panel)
        #expect(screen == CGRect(x: 50, y: 890, width: 150, height: 100))
    }

    @Test func testThumbnailOfRealPNGIsMadeAndSized() throws {
        let image = try #require(CGContext(
            data: nil, width: 600, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        let png = try #require(ScreenshotOutput.pngData(for: image))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("thumb-\(UUID().uuidString).png")
        try png.write(to: url)
        let thumb = try #require(ClotheslineThumbnail.make(url, maxPixels: 320))
        #expect(thumb.size.width <= 320)
        #expect(thumb.size.width > 0)
    }

    @Test func testNonImageGivesNoThumbnail() throws {
        let url = try writeFile([1, 2, 3, 4], named: "not-an-image.png")
        #expect(ClotheslineThumbnail.make(url) == nil)
    }
}
