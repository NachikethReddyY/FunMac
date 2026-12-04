import CoreGraphics

/// The geometry of the wavy line under a flagged word.
public enum Squiggle {
    private static let height: CGFloat = 4
    private static let gap: CGFloat = 1

    /// The band under a word box (AppKit, y up): the word's width, 4 pt tall, its top 1 pt below rect.minY.
    public static func band(under word: CGRect) -> CGRect {
        CGRect(x: word.minX, y: word.minY - gap - height, width: word.width, height: height)
    }

    /// A wave along `band` in band-local coordinates (origin at band.origin).
    public static func path(in band: CGRect, wavelength: CGFloat = 4, amplitude: CGFloat = 1.2) -> CGPath {
        let path = CGMutablePath()
        guard band.width > 0, band.height > 0, wavelength > 0 else { return path }
        let middle = band.height / 2
        let swing = min(abs(amplitude), middle)
        // Straight segments, short enough to look smooth. Unlike curves, they
        // have no control points outside the band.
        let step = wavelength / 8
        func point(_ x: CGFloat) -> CGPoint {
            CGPoint(x: x, y: middle + swing * sin(x / wavelength * 2 * .pi))
        }
        path.move(to: point(0))
        for x in stride(from: step, to: band.width, by: step) {
            path.addLine(to: point(x))
        }
        path.addLine(to: point(band.width))
        return path
    }
}
