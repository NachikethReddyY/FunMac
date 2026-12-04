import CoreGraphics

/// Decides whether a click belongs to a menu bar and must never be swallowed
/// by Presentation Mode. The menu bar is the one always-available exit when
/// clicks are captured, so this check is deliberately generous.
public enum MenuBarExemption {
    /// - Parameters:
    ///   - point: A point in AppKit global coordinates (origin bottom-left).
    ///   - screenFrames: Screen frames in the same coordinate space.
    ///   - menuBarHeight: Height of the exempt band at the top of each screen.
    /// - Returns: `true` when the point lies inside the top `menuBarHeight`
    ///   of any screen frame.
    public static func isExempt(
        point: CGPoint,
        screenFrames: [CGRect],
        menuBarHeight: CGFloat
    ) -> Bool {
        guard menuBarHeight > 0 else { return false }
        return screenFrames.contains { frame in
            point.x >= frame.minX && point.x <= frame.maxX
                && point.y >= frame.maxY - menuBarHeight && point.y <= frame.maxY
        }
    }
}
