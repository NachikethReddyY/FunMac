import CoreGraphics

/// A window that can be captured, in global top-left-origin points (the
/// coordinate space of `CGWindowListCopyWindowInfo`).
public struct WindowCandidate: Equatable, Sendable {
    public let id: UInt32
    public let frame: CGRect
    public let title: String
    public let ownerName: String
    public let layer: Int

    public init(id: UInt32, frame: CGRect, title: String, ownerName: String, layer: Int) {
        self.id = id
        self.frame = frame
        self.title = title
        self.ownerName = ownerName
        self.layer = layer
    }
}

public enum WindowPicker {
    /// The front-most ordinary window under `point`. `windows` must be ordered
    /// front to back. Menu bar, Dock and other non-normal layers are skipped,
    /// and so are tiny windows (dragging a handle, for example).
    public static func window(at point: CGPoint, in windows: [WindowCandidate]) -> WindowCandidate? {
        windows.first { window in
            window.layer == 0
                && window.frame.width >= 20
                && window.frame.height >= 20
                && window.frame.contains(point)
        }
    }
}
