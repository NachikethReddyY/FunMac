import AppKit
import CoreGraphics
import ScreenCaptureKit

/// Takes screenshots with ScreenCaptureKit at the screen's native pixel density.
/// Needs Screen Recording permission.
@MainActor
public enum ScreenCapturer {
    public enum CaptureError: Error, LocalizedError {
        case permissionDenied
        case screenNotFound
        case windowNotFound
        case pixelReadFailed

        public var errorDescription: String? {
            switch self {
            case .permissionDenied: "Ultra Mac needs Screen Recording permission. Allow it in System Settings → Privacy & Security."
            case .screenNotFound: "Could not find the display to capture."
            case .windowNotFound: "That window is no longer available."
            case .pixelReadFailed: "Could not read the color under the cursor."
            }
        }
    }

    public static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the system prompt the first time. Returns the current state.
    @discardableResult
    public static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    /// Captures `rect`, given in `screen`'s local points with a bottom-left origin.
    public static func captureRegion(_ rect: CGRect, on screen: NSScreen) async throws -> CGImage {
        guard hasPermission else { throw CaptureError.permissionDenied }
        let display = try await display(for: screen)
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = CaptureGeometry.flipToTopLeft(rect, screenHeight: screen.frame.height)
        let pixels = CaptureGeometry.pixelSize(for: rect, scale: screen.backingScaleFactor)
        configuration.width = pixels.width
        configuration.height = pixels.height
        configuration.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    public static func captureFullScreen(_ screen: NSScreen) async throws -> CGImage {
        try await captureRegion(CGRect(origin: .zero, size: screen.frame.size), on: screen)
    }

    /// Captures one window, including its content even when partly covered.
    public static func captureWindow(id: UInt32) async throws -> CGImage {
        guard hasPermission else { throw CaptureError.permissionDenied }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let window = content.windows.first(where: { $0.windowID == id }) else {
            throw CaptureError.windowNotFound
        }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = NSScreen.screens.first { $0.frame.intersects(windowFrameInAppKit(window.frame)) }?
            .backingScaleFactor ?? 2
        let configuration = SCStreamConfiguration()
        let pixels = CaptureGeometry.pixelSize(for: CGRect(origin: .zero, size: window.frame.size), scale: scale)
        configuration.width = pixels.width
        configuration.height = pixels.height
        configuration.showsCursor = false
        // The window alone, with transparent corners and no shadow, so it can sit on any background.
        configuration.shouldBeOpaque = false
        configuration.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    /// Windows currently on screen, front to back, as candidates for the window picker.
    public static func onScreenWindows() -> [WindowCandidate] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return info.compactMap { entry -> WindowCandidate? in
            guard let id = entry[kCGWindowNumber as String] as? UInt32,
                  let boundsDictionary = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDictionary) else { return nil }
            return WindowCandidate(
                id: id,
                frame: bounds,
                title: entry[kCGWindowName as String] as? String ?? "",
                ownerName: entry[kCGWindowOwnerName as String] as? String ?? "",
                layer: entry[kCGWindowLayer as String] as? Int ?? 0
            )
        }
    }

    /// The sRGB color of the single screen pixel at `point` (local points, bottom-left origin).
    public static func color(at point: CGPoint, on screen: NSScreen) async throws -> SampledColor {
        let rect = CGRect(x: point.x, y: point.y, width: 1, height: 1)
        let image = try await captureRegion(rect, on: screen)
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw CaptureError.pixelReadFailed }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return SampledColor(red: pixel[0], green: pixel[1], blue: pixel[2])
    }

    private static func display(for screen: NSScreen) async throws -> SCDisplay {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            throw CaptureError.screenNotFound
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else {
            throw CaptureError.screenNotFound
        }
        return display
    }

    /// ScreenCaptureKit window frames use the global top-left origin.
    private static func windowFrameInAppKit(_ frame: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CaptureGeometry.appKitRect(fromTopLeftGlobal: frame, primaryScreenHeight: primaryHeight)
    }
}
