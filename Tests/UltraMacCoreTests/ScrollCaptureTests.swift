import Foundation
import CoreGraphics
import Testing
@testable import UltraMacCore

struct ScrollCaptureTests {
    /// An image whose top rows are `top`, filled with a gray level per row.
    private func rowsImage(_ levels: [UInt8]) -> CGImage {
        let width = 8
        let height = levels.count
        var pixels = [UInt8]()
        for level in levels {
            pixels.append(contentsOf: [UInt8](repeating: level, count: width * 4))
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        // Row order: the first array element is the top row of the image.
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!
    }

    @Test func testIdenticalRowsHaveIdenticalSignatures() {
        let image = rowsImage([40, 40, 200])
        let signatures = ScrollCapture.rowSignatures(image)
        #expect(signatures.count == 3)
        #expect(signatures[0] == signatures[1])
        #expect(signatures[0] != signatures[2])
    }

    @Test func testCompositeAddsOnlyTheNewRows() throws {
        // First frame is 10 rows tall. The next frame overlaps it by 6 rows,
        // so it contributes 4 new rows: 14 in total.
        let first = rowsImage([UInt8](repeating: 10, count: 10))
        let next = rowsImage([UInt8](repeating: 20, count: 10))
        let joined = try #require(ScrollCapture.composite(first: first, pieces: [(frame: next, overlap: 6)]))
        #expect(joined.width == 8)
        #expect(joined.height == 14)
    }

    @Test func testCompositeWithNoPiecesIsTheFirstFrame() throws {
        let first = rowsImage([1, 2, 3, 4])
        let joined = try #require(ScrollCapture.composite(first: first, pieces: []))
        #expect(joined.height == 4)
    }

    @Test func testCompositeOfSeveralPiecesSumsTheirRows() throws {
        let first = rowsImage([UInt8](repeating: 0, count: 10))
        let piece = rowsImage([UInt8](repeating: 1, count: 10))
        let joined = try #require(ScrollCapture.composite(
            first: first,
            pieces: [(frame: piece, overlap: 5), (frame: piece, overlap: 5)]
        ))
        #expect(joined.height == 20)
    }
}
