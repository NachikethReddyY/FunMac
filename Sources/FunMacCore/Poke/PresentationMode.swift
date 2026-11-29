import ApplicationServices
import AppKit
import CoreGraphics
import Foundation

/// A mouse event source that can be started and stopped.
///
/// The handler receives the event type and a point in AppKit global
/// coordinates, and returns `true` to swallow the event.
public protocol EventTapping: AnyObject {
    func start(handler: @escaping (CGEventType, CGPoint) -> Bool) throws
    func stop()
}

public enum PresentationError: Error, Equatable {
    case accessibilityNotGranted
}

/// Swallows mouse clicks while presenting.
///
/// Presentation Mode captures every left/right/other mouse button down, up and
/// dragged event, forwards mouse-downs to Poke and hides the rest from the app
/// underneath. Because a bug here could leave the user unable to click, three
/// exits are always kept open:
///
/// - Clicks in the top menu bar band pass through (``MenuBarExemption``).
/// - The caller can call ``disable()`` from a global hotkey.
/// - A failsafe timer turns the mode off after ``maxDuration`` seconds.
///
/// A tap disabled by the system is re-enabled once; a second failure disables
/// Presentation Mode instead of fighting the system.
///
/// All calls are expected on the main thread. Points are AppKit global
/// coordinates (origin bottom-left).
public final class PresentationMode: @unchecked Sendable {
    private static let promptLock = NSLock()
    private nonisolated(unsafe) static var hasPrompted = false

    private let tapper: EventTapping
    private let trusted: () -> Bool
    private let maxDuration: TimeInterval
    private let now: () -> TimeInterval
    private let isExempt: (CGPoint) -> Bool
    private let onDisable: () -> Void
    private let onClick: (CGPoint) -> Void

    private var enabledAt: TimeInterval?
    private var hasReenabled = false
    private var failsafeTimer: Timer?

    /// - Parameters:
    ///   - tapper: The event tap that performs the swallowing.
    ///   - trusted: Whether Accessibility is granted. Defaults to the system
    ///     check, which prompts on the first call only.
    ///   - maxDuration: Hard limit on how long clicks may be swallowed.
    ///   - now: Monotonic time source, injectable for tests.
    ///   - isExempt: Menu bar test, injectable for tests.
    ///   - onDisable: Called when an enabled mode stops, including on failsafe shutdown.
    ///   - onClick: Called for every swallowed mouse-down so Poke can tap.
    public init(
        tapper: EventTapping,
        trusted: @escaping () -> Bool = PresentationMode.requestAccessibility,
        maxDuration: TimeInterval = 4 * 3600,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        isExempt: @escaping (CGPoint) -> Bool = PresentationMode.isInMenuBar,
        onDisable: @escaping () -> Void = {},
        onClick: @escaping (CGPoint) -> Void
    ) {
        self.tapper = tapper
        self.trusted = trusted
        self.maxDuration = maxDuration
        self.now = now
        self.isExempt = isExempt
        self.onDisable = onDisable
        self.onClick = onClick
    }

    public private(set) var isEnabled = false

    /// Test seam: whether the failsafe timer is scheduled.
    var hasFailsafeTimer: Bool { failsafeTimer != nil }

    public func enable() throws {
        guard !isEnabled else { return }
        guard trusted() else { throw PresentationError.accessibilityNotGranted }

        try tapper.start(handler: makeTapHandler())
        isEnabled = true
        enabledAt = now()
        hasReenabled = false
        startFailsafeTimer()
    }

    deinit {
        failsafeTimer?.invalidate()
        tapper.stop()
    }

    /// Turns the mode off and always stops the tap, even if called twice.
    public func disable() {
        let wasEnabled = isEnabled
        failsafeTimer?.invalidate()
        failsafeTimer = nil
        enabledAt = nil
        hasReenabled = false
        isEnabled = false
        tapper.stop()
        if wasEnabled { onDisable() }
    }

    /// Test seam: the timer calls this once a second.
    func checkExpiry() {
        guard isEnabled, let enabledAt else { return }
        guard now() - enabledAt >= maxDuration else { return }
        disable()
    }

    private func handle(_ type: CGEventType, _ point: CGPoint) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            handleTapDisabled()
            return false
        }
        guard isEnabled, Self.isMouseButtonEvent(type) else { return false }
        guard !isExempt(point) else { return false }

        if Self.isMouseDown(type) {
            onClick(point)
        }
        return true
    }

    private func handleTapDisabled() {
        guard isEnabled else { return }
        guard !hasReenabled else {
            disable()
            return
        }

        hasReenabled = true
        do {
            try tapper.start(handler: makeTapHandler())
        } catch {
            disable()
        }
    }

    /// The tap holds the handler for as long as it lives, so the closure must
    /// not retain this object: a leaked tap would keep swallowing clicks.
    private func makeTapHandler() -> (CGEventType, CGPoint) -> Bool {
        { [weak self] type, point in
            self?.handle(type, point) ?? false
        }
    }

    private func startFailsafeTimer() {
        failsafeTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkExpiry()
        }
        RunLoop.main.add(timer, forMode: .common)
        failsafeTimer = timer
    }

    private static func isMouseButtonEvent(_ type: CGEventType) -> Bool {
        switch type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged,
             .rightMouseDown, .rightMouseUp, .rightMouseDragged,
             .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            return true
        default:
            return false
        }
    }

    private static func isMouseDown(_ type: CGEventType) -> Bool {
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            return true
        default:
            return false
        }
    }

    /// Default menu bar exemption using the current screen layout.
    public static func isInMenuBar(_ point: CGPoint) -> Bool {
        MenuBarExemption.isExempt(
            point: point,
            screenFrames: NSScreen.screens.map(\.frame),
            menuBarHeight: NSStatusBar.system.thickness
        )
    }

    /// Default Accessibility check. The system prompt is requested on the
    /// first call only, so repeatedly toggling Presentation Mode does not
    /// spam the user with dialogs.
    public static func requestAccessibility() -> Bool {
        promptLock.lock()
        let shouldPrompt = !hasPrompted
        hasPrompted = true
        promptLock.unlock()

        // The literal value of kAXTrustedCheckOptionPrompt. Reading the
        // imported global trips Swift 6's shared-mutable-state check.
        let options = ["AXTrustedCheckOptionPrompt": shouldPrompt]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}
