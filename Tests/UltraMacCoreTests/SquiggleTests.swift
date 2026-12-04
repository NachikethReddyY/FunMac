import CoreGraphics
import Testing
@testable import UltraMacCore

struct SquiggleTests {
    private let word = CGRect(x: 100, y: 200, width: 40, height: 16)

    @Test func bandSitsUnderAndSpansTheWord() {
        let band = Squiggle.band(under: word)
        #expect(band.minX == word.minX)
        #expect(band.width == word.width)
        #expect(band.height == 4)
        #expect(band.maxY == word.minY - 1)
    }

    @Test func pathStaysInsideTheBand() {
        let band = Squiggle.band(under: word)
        let path = Squiggle.path(in: band)
        #expect(!path.isEmpty)
        // Band-local coordinates, control points included.
        let box = path.boundingBox
        #expect(box.minX >= 0)
        #expect(box.maxX <= band.width)
        #expect(box.minY >= 0)
        #expect(box.maxY <= band.height)
        #expect(box.width == band.width)
        #expect(box.height > 2)
    }

    @Test func tallWavesAreClampedToTheBand() {
        let band = Squiggle.band(under: word)
        let box = Squiggle.path(in: band, amplitude: 50).boundingBox
        #expect(box.minY >= 0)
        #expect(box.maxY <= band.height)
    }

    @Test func widerWordsHaveMorePoints() {
        let narrow = points(in: Squiggle.path(in: CGRect(x: 0, y: 0, width: 10, height: 4)))
        let wide = points(in: Squiggle.path(in: CGRect(x: 0, y: 0, width: 80, height: 4)))
        #expect(narrow > 1)
        #expect(wide > narrow)
    }

    @Test func emptyBandOrZeroWavelengthDrawsNothing() {
        #expect(Squiggle.path(in: CGRect(x: 0, y: 0, width: 0, height: 4)).isEmpty)
        #expect(Squiggle.path(in: CGRect(x: 0, y: 0, width: 20, height: 4), wavelength: 0).isEmpty)
    }

    @MainActor @Test func overlayFrameCoversEveryBandWithRoomForTheStroke() {
        let marks = [
            UnderlineMark(id: "a", kind: .spelling, rect: word),
            UnderlineMark(id: "b", kind: .grammar, rect: CGRect(x: -300, y: 20, width: 60, height: 16)),
        ]
        let frame = UnderlineOverlay.frame(for: marks)
        #expect(frame == CGRect(x: -302, y: 13, width: 444, height: 188))
    }

    private func points(in path: CGPath) -> Int {
        var count = 0
        path.applyWithBlock { _ in count += 1 }
        return count
    }
}
