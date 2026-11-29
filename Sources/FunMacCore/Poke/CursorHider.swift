import CoreGraphics
import Darwin
import Foundation

/// Hides and restores the real system cursor so only the Poke hand shows.
@MainActor
public protocol CursorHiding: AnyObject {
    func hide()
    func show()
}

/// Uses `CGDisplayHideCursor`. By default macOS only lets the frontmost app
/// hide the cursor, so this also sets the (private) `SetsCursorInBackground`
/// connection property, the same approach other cursor utilities use. If the
/// private symbols are missing on some macOS version, hiding simply does
/// nothing and the real cursor stays visible.
///
/// Hide and show are balanced: `show()` only undoes a hide this object did,
/// and the OS restores the cursor if the process exits.
@MainActor
public final class SystemCursorHider: CursorHiding {
    private var hidden = false

    public init() {}

    public func hide() {
        guard !hidden else { return }
        Self.allowCursorControlInBackground()
        CGDisplayHideCursor(CGMainDisplayID())
        hidden = true
    }

    public func show() {
        guard hidden else { return }
        CGDisplayShowCursor(CGMainDisplayID())
        hidden = false
    }

    private static func allowCursorControlInBackground() {
        typealias MainConnection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let handle = dlopen(nil, RTLD_NOW),
              let mainSym = dlsym(handle, "CGSMainConnectionID"),
              let setSym = dlsym(handle, "CGSSetConnectionProperty")
        else { return }
        let mainConnection = unsafeBitCast(mainSym, to: MainConnection.self)
        let setProperty = unsafeBitCast(setSym, to: SetProperty.self)
        let connection = mainConnection()
        _ = setProperty(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}
