import CoreGraphics
import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct ScreenshotFormatTests {
    private func defaults() -> UserDefaults {
        let name = "ScreenshotFormatTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func image() -> CGImage {
        CGContext(
            data: nil, width: 64, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!.makeImage()!
    }

    @Test func testEveryKindDefaultsToPNG() {
        let defaults = defaults()
        for kind in CaptureKind.allCases {
            #expect(ScreenshotSettings.format(for: kind, defaults: defaults) == .png)
        }
    }

    @Test func testFormatChoicePerKindIsKept() {
        let defaults = defaults()
        ScreenshotSettings.setFormat(.jpeg, for: .window, defaults: defaults)
        ScreenshotSettings.setFormat(.heic, for: .scroll, defaults: defaults)
        #expect(ScreenshotSettings.format(for: .window, defaults: defaults) == .jpeg)
        #expect(ScreenshotSettings.format(for: .scroll, defaults: defaults) == .heic)
        #expect(ScreenshotSettings.format(for: .region, defaults: defaults) == .png, "other kinds unchanged")
    }

    @Test func testExtensionsAndLossiness() {
        #expect(ImageFormat.png.fileExtension == "png")
        #expect(ImageFormat.jpeg.fileExtension == "jpg")
        #expect(ImageFormat.heic.fileExtension == "heic")
        #expect(!ImageFormat.png.isLossy)
        #expect(ImageFormat.jpeg.isLossy)
    }

    @Test func testSaveFolderDefaultsToMacOSFolderAndCanBeChanged() {
        let defaults = defaults()
        #expect(ScreenshotSettings.saveFolder(defaults: defaults) == ScreenshotOutput.defaultDirectory)
        let chosen = URL(fileURLWithPath: "/tmp/FunShots", isDirectory: true)
        ScreenshotSettings.setSaveFolder(chosen, defaults: defaults)
        #expect(ScreenshotSettings.saveFolder(defaults: defaults).path == "/tmp/FunShots")
        ScreenshotSettings.setSaveFolder(nil, defaults: defaults)
        #expect(ScreenshotSettings.saveFolder(defaults: defaults) == ScreenshotOutput.defaultDirectory)
    }

    @Test func testEncodersProduceTheRightFileSignature() throws {
        let png = try #require(ImageEncoder.encode(image(), as: .png))
        #expect(Array(png.prefix(4)) == [0x89, 0x50, 0x4E, 0x47])
        let jpeg = try #require(ImageEncoder.encode(image(), as: .jpeg))
        #expect(Array(jpeg.prefix(2)) == [0xFF, 0xD8])
        let tiff = try #require(ImageEncoder.encode(image(), as: .tiff))
        #expect(tiff.count > 0)
    }
}
