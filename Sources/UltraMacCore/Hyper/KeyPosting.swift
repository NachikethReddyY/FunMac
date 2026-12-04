import CoreGraphics
import Foundation

/// Sends a synthetic key down and up. A protocol so tests can record the keys.
@MainActor
public protocol KeyPosting: AnyObject {
    func post(keyCode: UInt16)
}

/// Posts real key events to the session through `CGEvent`.
///
/// Caps Lock (virtual key 57) is sent as a plain key down and up with this
/// poster. That is not verified on hardware; see the Logic pass note in the plan.
@MainActor
public final class CGKeyPoster: KeyPosting {
    public init() {}

    public func post(keyCode: UInt16) {
        for keyDown in [true, false] {
            CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: keyDown)?
                .post(tap: .cgSessionEventTap)
        }
    }
}
