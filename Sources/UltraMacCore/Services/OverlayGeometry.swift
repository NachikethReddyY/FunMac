import CoreGraphics

public enum OverlayGeometry {
    /// Converts an AppKit global point to coordinates local to a screen.
    /// Both coordinate systems use a bottom-left origin.
    public static func localPoint(global: CGPoint, screenFrame: CGRect) -> CGPoint {
        CGPoint(x: global.x - screenFrame.minX, y: global.y - screenFrame.minY)
    }

    public static func screenIndex(containing point: CGPoint, frames: [CGRect]) -> Int? {
        frames.firstIndex { $0.contains(point) }
    }
}
