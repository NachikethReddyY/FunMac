import AppKit
import CoreGraphics
import Foundation

public enum CGEventTapperError: Error, Equatable {
    case tapCreationFailed
}

/// A `CGEventTap`-backed ``EventTapping``.
///
/// The tap is installed at the session level and listens to left, right and
/// other mouse button down/up/dragged events. ``start(handler:)`` is
/// idempotent: calling it while a tap exists re-enables that tap instead of
/// installing a second one, which is what Presentation Mode needs after the
/// system disables a tap.
///
/// The handler receives AppKit global coordinates (origin bottom-left) so it
/// can be compared with `NSScreen` frames; `CGEvent` itself reports Quartz
/// coordinates (origin top-left of the main display).
public final class CGEventTapper: EventTapping, @unchecked Sendable {
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var handler: ((CGEventType, CGPoint) -> Bool)?

    public init() {}

    public func start(handler: @escaping (CGEventType, CGPoint) -> Bool) throws {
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
                let tapper = Unmanaged<CGEventTapper>.fromOpaque(userInfo).takeUnretainedValue()
                return tapper.process(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            self.handler = nil
            throw CGEventTapperError.tapCreationFailed
        }

        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = source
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
        // Never leave a tap swallowing events after this object goes away.
        if Thread.isMainThread {
            stop()
        } else if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
    }

    private func process(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        guard let handler else { return Unmanaged.passUnretained(event) }

        let point = appKitPoint(from: event.location)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // Let Presentation Mode decide whether to re-enable or stop.
            _ = handler(type, point)
            return Unmanaged.passUnretained(event)
        }

        return handler(type, point) ? nil : Unmanaged.passUnretained(event)
    }

    private func appKitPoint(from quartzPoint: CGPoint) -> CGPoint {
        guard let primaryScreenMaxY = NSScreen.screens.first?.frame.maxY else {
            return quartzPoint
        }
        return Self.appKitPoint(quartzPoint: quartzPoint, primaryScreenMaxY: primaryScreenMaxY)
    }

    static func appKitPoint(quartzPoint: CGPoint, primaryScreenMaxY: CGFloat) -> CGPoint {
        CGPoint(x: quartzPoint.x, y: primaryScreenMaxY - quartzPoint.y)
    }

    private static var eventMask: CGEventMask {
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged,
        ]
        return types.reduce(CGEventMask(0)) { mask, type in
            mask | (CGEventMask(1) << type.rawValue)
        }
    }
}
