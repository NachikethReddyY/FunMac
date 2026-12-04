import CoreGraphics
import Foundation
import Testing
@testable import UltraMacCore

@Suite struct AutoStyleTests {
    private func image(width: Int, height: Int) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }

    @Test func everyKindButCutOutIsStyled() {
        #expect(CaptureKind.allCases.filter(AutoStyle.applies) == [.region, .window, .fullScreen, .scroll])
    }

    @Test func windowCaptureDropsADrawnTitleBar() {
        for frame in ShotFrame.allCases {
            let style = ShotStyle(name: "Test", frame: frame)
            #expect(AutoStyle.effectiveStyle(style, for: .window).frame == (frame.isWindowChrome ? .none : frame))
            #expect(AutoStyle.effectiveStyle(style, for: .region) == style)
        }
    }

    @Test func transparentResultsAreSavedAsPNG() {
        let transparent = ShotStyle(name: "Clear", backdrop: .none)
        #expect(AutoStyle.savingKind(.region, styledWith: transparent) == .cutOut)
        #expect(AutoStyle.savingKind(.region, styledWith: ShotStyle(name: "Filled")) == .region)
    }

    @Test(arguments: [CanvasSize.fit, .aspect(width: 16, height: 9), .pixels(width: 1600, height: 900)])
    func previewOfAHugeScrollingCaptureStaysSmall(canvas: CanvasSize) throws {
        let tall = try image(width: 2000, height: 20_000)
        let style = ShotStyle(name: "Test", canvas: canvas)
        let factor = StylePreview.factor(for: [CGSize(width: 2000, height: 20_000)], style: style, scale: 2)
        let preview = try #require(ShotComposer.render(
            [ShotExport.resized(tall, to: .scale(Double(factor)))],
            style: StylePreview.style(style, shrunkBy: factor), scale: 2 * factor
        ))
        #expect(CGFloat(max(preview.width, preview.height)) <= StylePreview.maxEdge + 2)
    }

    @Test func smallPicturesPreviewAtFullSize() {
        let factor = StylePreview.factor(for: [CGSize(width: 400, height: 300)], style: ShotStyle(name: "Test"), scale: 2)
        #expect(factor == 1)
    }

    @Test func aWideRatioAroundATallCaptureIsLimited() {
        let canvas = ShotComposer.canvasSize(
            for: [CGSize(width: 2000, height: 20_000)],
            style: ShotStyle(name: "Test", canvas: .aspect(width: 16, height: 9)), scale: 2
        )
        #expect(canvas == CGSize(width: 16_384, height: 9216))
    }

    @Test func exportMultiplesArePixelsPerPoint() {
        #expect(ExportMultiple.factor(1, captureScale: 2) == 0.5)
        #expect(ExportMultiple.multiple(for: 1.5, captureScale: 2) == 3)
        #expect(ExportMultiple.multiple(for: 0.7, captureScale: 2) == nil)
    }
}
