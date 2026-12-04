import AppKit
import CoreGraphics
import Darwin
import Foundation

/// Hides and restores the real system cursor so only the Poke hand shows.
@MainActor
public protocol CursorHiding: AnyObject {
    func hide()
    func show()
}

/// The few system calls the hider needs, so the logic can be tested.
@MainActor
public protocol CursorBackend: AnyObject {
    var isCursorVisible: Bool { get }
    func setCursorControl(_ enabled: Bool) -> Bool
    func hideCursor() -> Bool
    func showCursor() -> Bool
}

/// Keeps the real cursor hidden for as long as it is asked to.
///
/// Cursor ownership lets us hide the pointer from a background app even when
/// the Dock takes over. Keep at most one hide outstanding and restore it before
/// giving up ownership, while the WindowServer still accepts our show request.
@MainActor
public final class SystemCursorHider: CursorHiding {
    private let backend: CursorBackend
    private var wantsHidden = false
    private var controlsCursor = false
    private var hideOutstanding = false
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    public init(backend: CursorBackend = SystemCursorBackend()) {
        self.backend = backend
    }

    isolated deinit {
        show()
        stopWatching()
    }

    public func hide() {
        guard !wantsHidden, backend.setCursorControl(true) else { return }
        if !controlsCursor {
            controlsCursor = true
            startWatching()
        }
        wantsHidden = true
        enforce()
    }

    public func show() {
        wantsHidden = false
        restore()
    }

    func enforce(refresh: Bool = false) {
        guard wantsHidden else {
            restore()
            return
        }
        if hideOutstanding {
            // Refresh after system transitions even if visibility is stale.
            guard refresh || backend.isCursorVisible, undoHide() else { return }
        }
        hideOutstanding = backend.hideCursor()
    }

    private func restore() {
        guard controlsCursor else { return }
        // Keep watching after a failed show or release so the next tick retries.
        guard undoHide(), backend.setCursorControl(false) else { return }
        controlsCursor = false
        stopWatching()
    }

    private func undoHide() -> Bool {
        guard hideOutstanding else { return true }
        guard backend.showCursor() else { return false }
        hideOutstanding = false
        return true
    }

    private func startWatching() {
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.enforce() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didWakeNotification,
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.enforce(refresh: true) }
            }
        }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        let center = NSWorkspace.shared.notificationCenter
        observers.forEach(center.removeObserver)
        observers.removeAll()
    }
}

/// Claims cursor control on Ultra Mac's WindowServer connection for the duration
/// of a hide. If the SPI is unavailable, Poke can still draw its overlay.
@MainActor
public final class SystemCursorBackend: CursorBackend {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
    private typealias IsVisible = @convention(c) () -> Bool

    private final class SkyLight {
        private let library: UnsafeMutableRawPointer
        let mainConnection: MainConnection
        let setProperty: SetProperty
        let isVisible: IsVisible

        init?() {
            guard let library = dlopen(
                "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_LAZY
            ) else { return nil }
            guard let connection = dlsym(library, "SLSMainConnectionID"),
                  let setProperty = dlsym(library, "SLSSetConnectionProperty"),
                  let isVisible = dlsym(library, "SLCursorIsVisible") else {
                dlclose(library)
                return nil
            }
            self.library = library
            self.mainConnection = unsafeBitCast(connection, to: MainConnection.self)
            self.setProperty = unsafeBitCast(setProperty, to: SetProperty.self)
            self.isVisible = unsafeBitCast(isVisible, to: IsVisible.self)
        }

        deinit { dlclose(library) }
    }

    private static let skyLight = SkyLight()
    private var connection: Int32?

    public init() {}

    public var isCursorVisible: Bool {
        guard connection != nil, let skyLight = Self.skyLight else { return true }
        return skyLight.isVisible()
    }

    public func hideCursor() -> Bool {
        connection != nil && CGDisplayHideCursor(CGMainDisplayID()) == .success
    }

    public func showCursor() -> Bool {
        connection != nil && CGDisplayShowCursor(CGMainDisplayID()) == .success
    }

    public func setCursorControl(_ enabled: Bool) -> Bool {
        guard let skyLight = Self.skyLight else { return false }
        let connection = self.connection ?? skyLight.mainConnection()
        guard connection > 0 else { return false }

        func set(_ key: String, _ value: Bool) -> Bool {
            skyLight.setProperty(connection, connection, key as CFString, value ? kCFBooleanTrue : kCFBooleanFalse) == 0
        }

        if enabled {
            guard set("SetsCursorInBackground", true) else { return false }
            // The Dock can override a hide even with SetsCursorInBackground.
            // AlwaysOwnsCursor is the WindowServer property used by macOS Zoom.
            guard set("AlwaysOwnsCursor", true) else {
                _ = set("SetsCursorInBackground", false)
                return false
            }
            self.connection = connection
            return true
        }

        guard set("AlwaysOwnsCursor", false), set("SetsCursorInBackground", false) else { return false }
        self.connection = nil
        return true
    }
}
