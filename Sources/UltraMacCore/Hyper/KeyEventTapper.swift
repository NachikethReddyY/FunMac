import CoreGraphics
import Foundation

/// A keyboard event, reduced to what Hyper Key needs.
public enum KeyTapEvent: Equatable, Sendable {
    case keyDown(UInt16)
    case keyUp(UInt16)
    case flagsChanged
    /// The system disabled the tap. The tapper re-enables it after the handler returns.
    case tapDisabled
}

/// What the tap does with the event it just reported.
public enum KeyTapResponse: Equatable, Sendable {
    /// Drop the event.
    case drop
    /// Pass the event on unchanged.
    case pass
    /// Pass the event on with these flags added.
    case passAddingFlags(CGEventFlags)
}

/// A keyboard event source that can be started and stopped. The Hyper Key
/// counterpart of `EventTapping`, which only carries mouse points.
public protocol KeyEventTapping: AnyObject {
    func start(handler: @escaping (KeyTapEvent) -> KeyTapResponse) throws
    func stop()
}

public enum KeyEventTapperError: Error, Equatable {
    case tapCreationFailed
}

/// A `CGEventTap`-backed ``KeyEventTapping``. Installs a default (active) tap
/// for key down, key up and flags changed, on the main run loop.
public final class CGKeyEventTapper: KeyEventTapping, @unchecked Sendable {
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var handler: ((KeyTapEvent) -> KeyTapResponse)?

    public init() {}

    public func start(handler: @escaping (KeyTapEvent) -> KeyTapResponse) throws {
        self.handler = handler
        if let tap {
            if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let tapper = Unmanaged<CGKeyEventTapper>.fromOpaque(userInfo).takeUnretainedValue()
                return tapper.process(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            self.handler = nil
            throw KeyEventTapperError.tapCreationFailed
        }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    public func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFRunLoopSourceInvalidate(source)
        }
        if let tap {
            CFMachPortInvalidate(tap)
        }
        tap = nil
        runLoopSource = nil
        handler = nil
    }

    deinit {
        // Never leave a tap swallowing keys after this object goes away.
        if Thread.isMainThread {
            stop()
        } else if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    private func process(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard let handler else { return Unmanaged.passUnretained(event) }
        // Pastes posted by dictation must not become Hyper chords.
        if event.getIntegerValueField(.eventSourceUserData) == SyntheticEvent.marker {
            return Unmanaged.passUnretained(event)
        }

        let input: KeyTapEvent
        switch type {
        case .keyDown:
            input = .keyDown(UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)))
        case .keyUp:
            input = .keyUp(UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)))
        case .flagsChanged:
            input = .flagsChanged
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            _ = handler(.tapDisabled)
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }

        switch handler(input) {
        case .drop:
            return nil
        case .pass:
            return Unmanaged.passUnretained(event)
        case .passAddingFlags(let flags):
            event.flags = event.flags.union(flags)
            return Unmanaged.passUnretained(event)
        }
    }

    private static var eventMask: CGEventMask {
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        return types.reduce(CGEventMask(0)) { mask, type in
            mask | (CGEventMask(1) << type.rawValue)
        }
    }
}
