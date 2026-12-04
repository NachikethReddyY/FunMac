import Foundation
import CoreGraphics
import Testing
@testable import UltraMacCore

@MainActor
struct CutOutTests {
    private func plainImage() -> CGImage {
        let context = CGContext(
            data: nil, width: 200, height: 150, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 200, height: 150))
        return context.makeImage()!
    }

    @Test func testCutOutAlwaysSavesAsPNGSoItKeepsTransparency() {
        let defaults = UserDefaults(suiteName: "cutout-\(UUID().uuidString)")!
        ScreenshotSettings.setFormat(.jpeg, for: .cutOut, defaults: defaults)
        #expect(ScreenshotSettings.format(for: .cutOut, defaults: defaults) == .png)
    }

    @Test func testBackgroundRemovalRunsAndReturnsNilOrAnImage() throws {
        // A plain picture has no subject: the result is nil, and nothing crashes.
        let result = try BackgroundRemover.cutOut(plainImage())
        if let result {
            #expect(result.width > 0 && result.height > 0)
        }
    }
}
