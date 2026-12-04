import CoreGraphics

/// Pure rectangle and point math for screenshots. No AppKit, so it is unit-tested.
public enum CaptureGeometry {
    public struct Segment: Equatable, Sendable {
        public var from: CGPoint
        public var to: CGPoint

        public init(from: CGPoint, to: CGPoint) {
            self.from = from
            self.to = to
        }
    }

    public struct Guides: Equatable, Sendable {
        public var horizontal: Segment
        public var vertical: Segment
    }

    /// The rectangle spanned by two corner points, whatever their order.
    public static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// `rect` limited to `bounds`. Returns `.zero` when they do not overlap.
    public static func clamp(_ rect: CGRect, to bounds: CGRect) -> CGRect {
        let result = rect.intersection(bounds)
        return result.isNull ? .zero : result
    }

    /// Converts a rect given with a bottom-left origin (AppKit) into one with a
    /// top-left origin (ScreenCaptureKit `sourceRect`), for a screen this tall.
    public static func flipToTopLeft(_ rect: CGRect, screenHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: screenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Pixel dimensions for a point rect at a backing scale. Never below 1.
    public static func pixelSize(for rect: CGRect, scale: CGFloat) -> (width: Int, height: Int) {
        (
            max(1, Int((rect.width * scale).rounded())),
            max(1, Int((rect.height * scale).rounded()))
        )
    }

    /// Full-width and full-height lines through `point`, spanning `bounds`.
    public static func guideLines(through point: CGPoint, in bounds: CGRect) -> Guides {
        Guides(
            horizontal: Segment(from: CGPoint(x: bounds.minX, y: point.y), to: CGPoint(x: bounds.maxX, y: point.y)),
            vertical: Segment(from: CGPoint(x: point.x, y: bounds.minY), to: CGPoint(x: point.x, y: bounds.maxY))
        )
    }

    /// Whether a drag is big enough to count as a selection. A plain click
    /// would otherwise capture an empty rectangle.
    public static func isLargeEnough(_ rect: CGRect, minimum: CGFloat = 4) -> Bool {
        rect.width >= minimum && rect.height >= minimum
    }
}

extension CaptureGeometry {
    /// Converts a rect in global top-left-origin coordinates (Core Graphics
    /// window bounds) into AppKit's global bottom-left coordinates. The
    /// primary screen's height anchors both systems.
    public static func appKitRect(fromTopLeftGlobal rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: primaryScreenHeight - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }
}
