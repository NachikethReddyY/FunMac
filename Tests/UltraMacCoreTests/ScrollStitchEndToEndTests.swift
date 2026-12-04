import CoreGraphics
import Foundation
import Testing
@testable import UltraMacCore

/// Stitches frames cut from a long page, the way a scroll produces them, and
/// checks the result is the page again.
@MainActor
struct ScrollStitchEndToEndTests {
    private let width = 48

    /// A page whose every row is different, top row first.
    private func page(height: Int) -> CGImage {
        var bytes = [UInt8]()
        bytes.reserveCapacity(width * height * 4)
        for row in 0..<height {
            let level = UInt8((row * 37) % 251)
            for column in 0..<width {
                bytes += [level, UInt8(column * 5), UInt8(row % 200), 255]
            }
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
    }

    /// The frame a viewport shows when the page is scrolled to `top`.
    private func frame(of page: CGImage, top: Int, height: Int) -> CGImage {
        page.cropping(to: CGRect(x: 0, y: top, width: width, height: height))!
    }

    @Test func testStitchedFramesRebuildTheWholePage() throws {
        let pageHeight = 600, viewport = 200, step = 120
        let source = page(height: pageHeight)

        // Scrolling steps down, and the last frame reaches the very bottom of the page.
        var tops = Array(stride(from: 0, through: pageHeight - viewport, by: step))
        if tops.last != pageHeight - viewport { tops.append(pageHeight - viewport) }
        let frames = tops.map { frame(of: source, top: $0, height: viewport) }

        var pieces: [(frame: CGImage, overlap: Int)] = []
        var previous = ScrollCapture.rowSignatures(frames[0])
        for next in frames.dropFirst() {
            let nextRows = ScrollCapture.rowSignatures(next)
            let overlap = try #require(ScrollStitcher.overlap(previous: previous, next: nextRows, minimumOverlap: 8))
            pieces.append((frame: next, overlap: overlap))
            previous = nextRows
        }

        let stitched = try #require(ScrollCapture.composite(first: frames[0], pieces: pieces))
        #expect(stitched.height == pageHeight, "stitched height matches the page")
        #expect(ScrollCapture.rowSignatures(stitched) == ScrollCapture.rowSignatures(source), "rows are in page order")
    }

    /// A scroller that moves by what it is asked, clamped to the page, with
    /// each frame showing the viewport at its offset.
    @Test func testRecoversWhenAScrollOvershootsTheOverlap() async throws {
        let pageHeight = 900, viewport = 200
        let source = page(height: pageHeight)
        var offset = 0
        let result = try await ScrollCapture.stitch(
            viewportHeight: viewport,
            scroll: { delta in
                // Each scroll moves the page far more than the viewport can hold.
                // A negative delta scrolls down the page, so the viewport moves further down.
                let moved = -Int(delta) * 3
                offset = min(max(0, offset + moved), pageHeight - viewport)
            },
            captureFrame: { frame(of: source, top: offset, height: viewport) },
            wait: {},
            maxFrames: 40
        )
        #expect(result.height == pageHeight, "the whole page is recovered despite the overshoot, got \(result.height)")
        // The first frame is at the top of the page, so the stitched result starts with it.
        #expect(Array(ScrollCapture.rowSignatures(result).prefix(viewport)) == Array(ScrollCapture.rowSignatures(frame(of: source, top: 0, height: viewport))))
    }
}
