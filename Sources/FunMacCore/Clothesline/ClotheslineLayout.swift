import CoreGraphics

/// Where things sit on the line. Pure geometry, so it can be tested without a screen.
///
/// The rope hangs as a parabola from edge to edge, as Tendedero draws it: it
/// is highest at both ends and dips in the middle. Each card hangs from a
/// clothespin clipped to the rope at its own x.
public enum ClotheslineLayout {
    /// Copied from Tendedero's layout: a 150-point card, a 104-point photo,
    /// and cards 174 points apart.
    public static let cardWidth: CGFloat = 150
    /// The largest a photo is drawn, inside the glass frame.
    public static let photoSize = CGSize(width: 136, height: 104)
    /// The glass frame's inset around the photo.
    public static let frameInset: CGFloat = 4
    public static let cardHeight: CGFloat = 104 + 2 * 4
    public static let spacing: CGFloat = 24
    public static let sideMargin: CGFloat = 24
    public static let ropeTop: CGFloat = 10
    /// How far the rope dips at its lowest point, as Tendedero computes it.
    public static func sag(width: CGFloat) -> CGFloat { min(30, width * 0.018) }
    /// Where a clothespin's centre sits, just under the rope.
    public static let pinDrop: CGFloat = 9.5

    /// The height of the rope above the top of the line at horizontal position `x`.
    public static func ropeY(x: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return ropeTop }
        let f = min(max(x / width, 0), 1)
        return ropeTop + 4 * sag(width: width) * f * (1 - f)
    }

    /// Centre x of the clothespin for card `index`, counting from the left.
    public static func pinX(index: Int) -> CGFloat {
        sideMargin + cardWidth / 2 + CGFloat(index) * (cardWidth + spacing)
    }

    /// Where card `index` is centred, in the line's top-left-origin coordinates.
    public static func cardCenter(index: Int, width: CGFloat) -> CGPoint {
        let x = pinX(index: index)
        let pinY = ropeY(x: x, width: width) + pinDrop
        return CGPoint(x: x, y: pinY + 6 + cardHeight / 2)
    }

    /// How many cards fit across `width`.
    public static func capacity(forWidth width: CGFloat) -> Int {
        let usable = width - 2 * sideMargin
        guard usable > cardWidth else { return 1 }
        return Int((usable + spacing) / (cardWidth + spacing))
    }
}
