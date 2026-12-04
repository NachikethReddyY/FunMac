import CoreGraphics
import Testing
@testable import UltraMacCore

struct AnnotationRendererTests {
    private func solidImage(width: Int, height: Int) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// Reads one pixel from a rendered image, top-left origin.
    private func pixel(_ image: CGImage, x: Int, y: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return bytes
    }

    @Test func testNoAnnotationsReturnsSameSize() throws {
        let rendered = try #require(AnnotationRenderer.render(base: solidImage(width: 80, height: 60), annotations: []))
        #expect(rendered.width == 80)
        #expect(rendered.height == 60)
    }

    @Test func testHighlightChangesPixelsInsideItsRect() throws {
        let base = solidImage(width: 100, height: 100)
        let rendered = try #require(AnnotationRenderer.render(
            base: base,
            annotations: [.highlight(CGRect(x: 10, y: 10, width: 40, height: 40))]
        ))
        #expect(pixel(rendered, x: 20, y: 20) != pixel(base, x: 20, y: 20))
        #expect(pixel(rendered, x: 90, y: 90) == pixel(base, x: 90, y: 90))
    }

    @Test func testBlurKeepsTheImageSize() throws {
        let rendered = try #require(AnnotationRenderer.render(
            base: solidImage(width: 120, height: 90),
            annotations: [.blur(CGRect(x: 5, y: 5, width: 50, height: 30))]
        ))
        #expect(rendered.width == 120)
        #expect(rendered.height == 90)
    }

    @Test func testStepAndArrowRenderWithoutCrashing() throws {
        let rendered = try #require(AnnotationRenderer.render(
            base: solidImage(width: 200, height: 150),
            annotations: [
                .arrow(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 150, y: 120)),
                .step(number: 1, at: CGPoint(x: 100, y: 75)),
                .rectangle(CGRect(x: 20, y: 20, width: 60, height: 40)),
            ]
        ))
        #expect(rendered.width == 200)
    }
}
