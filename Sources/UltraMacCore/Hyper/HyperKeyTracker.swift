import Foundation

/// Pure state machine for the Hyper key.
///
/// The service turns each tap event into an `Input` and applies the returned
/// `Decision`. Nothing here touches the system, so every rule can be tested.
///
/// Rules:
/// - While the Hyper key is held, a bound key dispatches its binding once and
///   is swallowed. Its auto-repeat and key-up are swallowed too.
/// - While held, an unbound key passes through with the Hyper flags added.
/// - Without the Hyper key held, keys pass through unchanged.
/// - Key-ups for swallowed keys are swallowed even after the Hyper key is released,
///   so the app never sees a key-up for a key-down it did not get.
/// - Tap alone: if the Hyper key goes down and up with no other key pressed
///   while it was held, the release emits `.emitTap` for the chosen key, when
///   one is set. Any other key-down, or a modifier press, during the hold cancels that.
public struct HyperKeyTracker: Equatable, Sendable {
    /// An event from the tap, reduced to the values the rules need.
    public enum Input: Equatable, Sendable {
        /// The trigger key (F19, produced by the `hidutil` remap) went down.
        case hyperDown
        /// The trigger key went up.
        case hyperUp
        /// A non-trigger key went down.
        case keyDown(UInt16)
        /// A non-trigger key went up.
        case keyUp(UInt16)
        /// A modifier changed. `hyperKeyDown` is the physical state of the
        /// trigger key, read from the system. Held state is cleared when the
        /// trigger is no longer down, which covers a key-up that was missed.
        case flagsChanged(hyperKeyDown: Bool)
        /// Clears all held state (focus change, sleep, watchdog timeout).
        case reset
    }

    /// What the tap should do with the event.
    public enum Decision: Equatable, Sendable {
        /// Drop the event.
        case swallow
        /// Drop the event and run the binding for `keyCode`.
        case dispatch(keyCode: UInt16)
        /// Pass the event on with the Hyper flags added.
        case passThroughWithFlags
        /// Pass the event on unchanged.
        case passThrough
        /// Drop the Hyper key-up and send a key down and up for `keyCode`,
        /// because the Hyper key was tapped alone.
        case emitTap(keyCode: UInt16)
    }

    /// Whether the Hyper key is currently held.
    public private(set) var isHeld = false
    /// Keys whose key-down was swallowed. Their key-up is swallowed as well.
    public private(set) var swallowedKeys: Set<UInt16> = []
    /// Key codes that have a Hyper binding.
    public private(set) var boundKeyCodes: Set<UInt16>
    /// Key code sent when the Hyper key is tapped alone. `nil` sends nothing.
    public private(set) var tapKeyCode: UInt16?
    /// True from a Hyper key-down until another key or a modifier is pressed
    /// during the hold. A release while still true is a tap.
    private var tapCandidate = false

    public init(boundKeyCodes: Set<UInt16> = [], tapKeyCode: UInt16? = nil) {
        self.boundKeyCodes = boundKeyCodes
        self.tapKeyCode = tapKeyCode
    }

    /// Replaces the set of bound key codes.
    public mutating func setBoundKeyCodes(_ keyCodes: Set<UInt16>) {
        boundKeyCodes = keyCodes
    }

    /// Sets the key code sent for a lone tap. `nil` sends nothing.
    public mutating func setTapKeyCode(_ keyCode: UInt16?) {
        tapKeyCode = keyCode
    }

    /// Applies one input and returns what the tap should do with it.
    public mutating func handle(_ input: Input) -> Decision {
        switch input {
        case .hyperDown:
            // Auto-repeat of the Hyper key arrives as more hyperDown inputs while
            // held. Only the first one starts a tap candidate.
            if !isHeld { tapCandidate = true }
            isHeld = true
            return .swallow

        case .hyperUp:
            let tap = tapCandidate ? tapKeyCode : nil
            isHeld = false
            tapCandidate = false
            if let tap { return .emitTap(keyCode: tap) }
            return .swallow

        case .keyDown(let keyCode):
            // Any key-down during the hold means the Hyper key is not being tapped alone.
            tapCandidate = false
            guard isHeld else { return .passThrough }
            guard boundKeyCodes.contains(keyCode) else { return .passThroughWithFlags }
            // Auto-repeat of a bound key must not dispatch the binding again.
            if swallowedKeys.contains(keyCode) { return .swallow }
            swallowedKeys.insert(keyCode)
            return .dispatch(keyCode: keyCode)

        case .keyUp(let keyCode):
            if swallowedKeys.remove(keyCode) != nil { return .swallow }
            return isHeld ? .passThroughWithFlags : .passThrough

        case .flagsChanged(let hyperKeyDown):
            if isHeld && !hyperKeyDown {
                clear()
            } else if isHeld {
                // A modifier was pressed during the hold, so it is a chord, not a tap.
                tapCandidate = false
            }
            return .passThrough

        case .reset:
            clear()
            return .passThrough
        }
    }

    private mutating func clear() {
        isHeld = false
        tapCandidate = false
        swallowedKeys.removeAll()
    }
}
