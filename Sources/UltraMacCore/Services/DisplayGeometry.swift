import AppKit

struct DisplayGeometry: Equatable, Sendable {
    let id: CGDirectDisplayID
    let frame: CGRect
    let scale: CGFloat

    @MainActor
    init?(_ screen: NSScreen) {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        id = number.uint32Value
        frame = screen.frame
        scale = screen.backingScaleFactor
    }

    @MainActor
    static func builtInScreen() -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let display = DisplayGeometry(screen) else { return false }
            return CGDisplayIsBuiltin(display.id) != 0
        }
    }
}
