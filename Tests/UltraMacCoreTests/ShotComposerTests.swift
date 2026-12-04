import CoreGraphics
import Foundation
import Testing
@testable import UltraMacCore

struct ShotComposerTests {
    private func image(width: Int = 200, height: Int = 100) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // A red top half shows which way up the result is.
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: height / 2, width: width, height: height - height / 2))
        return context.makeImage()!
    }

    /// Reads one pixel, top-left origin.
    private func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return bytes
    }

    private func style(
        _ backdrop: Backdrop = .none, frame: ShotFrame = .none, canvas: CanvasSize = .fit,
        layout: MultiLayout = .row, shadow: Double = 0
    ) -> ShotStyle {
        ShotStyle(name: "Test", backdrop: backdrop, cornerRadius: 0, shadow: shadow, frame: frame,
                  canvas: canvas, layout: layout)
    }

    @Test func fitCanvasIsContentPlusPadding() throws {
        let result = try #require(ShotComposer.render([image()], style: style()))
        #expect(result.width == 232)
        #expect(result.height == 132)
        // The screenshot is upright and placed after the padding.
        #expect(pixel(result, x: 100, y: 20) == [255, 0, 0, 255])
        #expect(pixel(result, x: 100, y: 110) == [0, 255, 0, 255])
    }

    @Test func exactPixelsAndAspect() throws {
        let exact = try #require(ShotComposer.render([image()], style: style(canvas: .pixels(width: 1600, height: 900))))
        #expect(exact.width == 1600)
        #expect(exact.height == 900)
        let small = try #require(ShotComposer.render([image()], style: style(canvas: .pixels(width: 116, height: 66))))
        #expect(small.width == 116)
        #expect(pixel(small, x: 58, y: 15) == [255, 0, 0, 255])
        let square = try #require(ShotComposer.render([image()], style: style(canvas: .aspect(width: 1, height: 1))))
        #expect(square.width == 232)
        #expect(square.height == 232)
    }

    @Test func layoutsArrangeSeveralImages() throws {
        let one = try #require(ShotComposer.render([image()], style: style()))
        let row = try #require(ShotComposer.render([image(), image()], style: style()))
        #expect(row.width > one.width)
        let column = try #require(ShotComposer.render([image(), image()], style: style(layout: .column)))
        #expect(column.height > row.height)
        let grid = try #require(ShotComposer.render(Array(repeating: image(), count: 4), style: style(layout: .grid)))
        // Two columns, so as wide as a row of two before padding, and taller.
        #expect(grid.height > row.height)
        #expect(grid.width < 3 * 200)
    }

    @Test func backdrops() throws {
        let clear = try #require(ShotComposer.render([image()], style: style()))
        #expect(pixel(clear, x: 0, y: 0)[3] == 0)
        let blue = RGBA(r: 0, g: 0, b: 1)
        let solid = try #require(ShotComposer.render([image()], style: style(.solid(blue))))
        #expect(pixel(solid, x: 0, y: 0) == [0, 0, 255, 255])
        let across = try #require(ShotComposer.render([image()], style: style(.gradient([.black, .white], angleDegrees: 0))))
        #expect(pixel(across, x: 0, y: 0)[0] < pixel(across, x: across.width - 1, y: 0)[0])
        let missing = try #require(ShotComposer.render([image()], style: style(.wallpaper)))
        #expect(pixel(missing, x: 0, y: 0)[3] == 255)
        let paper = try #require(ShotComposer.render([image()], style: style(.wallpaper), wallpaper: image()))
        #expect(pixel(paper, x: 0, y: 0) == [255, 0, 0, 255])
        let blurred = try #require(ShotComposer.render([image()], style: style(.blurred)))
        #expect(pixel(blurred, x: 0, y: 0)[3] == 255)
    }

    @Test func shadowDarkensBelowTheShot() throws {
        let flat = try #require(ShotComposer.render([image()], style: style(.solid(.white))))
        let shaded = try #require(ShotComposer.render([image()], style: style(.solid(.white), shadow: 1)))
        #expect(pixel(flat, x: 116, y: 120) == [255, 255, 255, 255])
        #expect(pixel(shaded, x: 116, y: 120)[0] < 250)
    }

    @Test func everyFrameRenders() throws {
        for frame in ShotFrame.allCases {
            var framed = style(frame: frame, shadow: 0.5)
            framed.browserTitle = "example.com/a/very/long/address/that/has/to/be/cut/short"
            framed.cornerRadius = 12
            let portrait = image(width: 400, height: 860)
            let result = try #require(ShotComposer.render([portrait], style: framed))
            #expect(result.width >= 400)
            #expect(result.height >= 860)
        }
    }

    @Test func frameInsets() {
        let content = CGSize(width: 400, height: 860)
        let phone = ShotFrames.contentInsets(for: .phone, contentSize: content, scale: 2)
        #expect(phone.outer.width > content.width)
        #expect(phone.outer.height > content.height)
        #expect(phone.screen.size == content)
        let window = ShotFrames.contentInsets(for: .windowLight, contentSize: content, scale: 2)
        #expect(window.screen.minY == 56)
        #expect(window.outer.height == 916)
        // A wide shot is cropped by a phone and fits whole on a laptop.
        let wide = CGSize(width: 1000, height: 500)
        #expect(ShotFrames.contentInsets(for: .phone, contentSize: wide, scale: 2).screen.width < 500)
        let laptop = ShotFrames.contentInsets(for: .laptop, contentSize: wide, scale: 2)
        #expect(laptop.screen.width >= 1000)
        #expect(laptop.screen.height >= 500)
    }

    @Test func nothingToRenderIsNil() {
        #expect(ShotComposer.render([], style: style()) == nil)
        #expect(ShotComposer.render([image()], style: style(canvas: .pixels(width: 0, height: 10))) == nil)
    }

    @Test func exportResizesAndClamps() throws {
        let base = image()
        #expect(ShotExport.resized(base, to: .original) === base)
        #expect(ShotExport.resized(base, to: .width(100)).height == 50)
        #expect(ShotExport.resized(base, to: .longEdge(400)).height == 200)
        #expect(ShotExport.resized(base, to: .scale(2)).width == 400)
        #expect(ShotExport.resized(base, to: .width(1)).width == 16)
        #expect(ShotExport.resized(base, to: .longEdge(100_000)).width == 16_384)
        #expect(ShotExport.fileExtension(ExportOptions(format: .jpeg)) == "jpg")
    }
}
