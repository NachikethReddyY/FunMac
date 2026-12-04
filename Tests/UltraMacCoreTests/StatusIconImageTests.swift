import AppKit
import Testing
@testable import UltraMacCore

@MainActor
struct StatusIconImageTests {
    @Test func testIconWithoutDotIsATemplate() throws {
        let image = try #require(StatusIconImage.make(symbol: "sparkles", dot: nil))
        #expect(image.isTemplate)
    }

    @Test func testIconWithDotIsColored() throws {
        let image = try #require(StatusIconImage.make(symbol: "sparkles", dot: .systemGreen))
        #expect(!image.isTemplate)
        #expect(StatusIconImage.pngData(of: image) != nil)
    }

    @Test func testDotIconIsDrawnWithGreenPixels() throws {
        let image = try #require(StatusIconImage.make(symbol: "circle.fill", dot: .systemGreen))
        let data = try #require(StatusIconImage.pngData(of: image))
        let rep = try #require(NSBitmapImageRep(data: data))
        // The corner where the dot sits must contain green, not only the outline.
        let x = rep.pixelsWide - 2
        let y = rep.pixelsHigh - 2
        let color = try #require(rep.colorAt(x: x, y: y))
        #expect(color.greenComponent > color.redComponent, "dot should be green in the corner")
    }
}
