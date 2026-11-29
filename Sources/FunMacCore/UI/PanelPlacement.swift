import CoreGraphics

/// Pure geometry for placing the launcher panel under the menu bar item.
public enum PanelPlacement {
    /// Keeps the panel at least this far from the screen's visible edges.
    public static let edgeMargin: CGFloat = 8

    /// Returns the bottom-left origin for a panel of `size` that hangs
    /// centred below `anchor` (the status item, in screen coordinates),
    /// shifted horizontally so it stays inside `screen`.
    public static func origin(
        anchor: CGRect,
        size: CGSize,
        screen: CGRect,
        gap: CGFloat = 4
    ) -> CGPoint {
        let idealX = anchor.midX - size.width / 2
        let minX = screen.minX + edgeMargin
        let maxX = screen.maxX - size.width - edgeMargin
        let x = min(max(idealX, minX), max(minX, maxX))
        let y = max(anchor.minY - gap - size.height, screen.minY + edgeMargin)
        return CGPoint(x: x, y: y)
    }
}
