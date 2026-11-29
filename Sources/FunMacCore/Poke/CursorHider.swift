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
    func hideCursor()
    func showCursor()
    func allowControlInBackground()
}

/// Keeps the real cursor hidden for as long as it is asked to.
///
/// macOS quietly shows the cursor again in several situations (Cmd-Tab app
/// switching, Mission Control, some apps changing the cursor). So while hidden
/// this re-checks on a short timer and on every app switch, and hides again
/// whenever the cursor has come back. Calls are balanced: it tracks how many
/// hides it has made and undoes exactly those on `show()`.
@MainActor
public final class SystemCursorHider: CursorHiding {
    private let backend: CursorBackend
    private var wanted = false
    private var hideCalls = 0
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    public init(backend: CursorBackend = SystemCursorBackend()) {
        self.backend = backend
    }

    isolated deinit {
        stopWatching()
    }

    public func hide() {
        guard !wanted else { return }
        wanted = true
        enforce()
        startWatching()
    }

    public func show() {
        guard wanted else { return }
        wanted = false
        stopWatching()
        var guardCount = 0
        while hideCalls > 0 && guardCount < 16 {
            backend.showCursor()
            hideCalls -= 1
            guardCount += 1
        }
        hideCalls = 0
        // A system reset can leave nothing for us to undo, but never leave
        // the cursor hidden after Poke stops.
        if !backend.isCursorVisible { backend.showCursor() }
    }

    /// Hides the cursor again if the system brought it back.
    func enforce() {
        guard wanted else { return }
        backend.allowControlInBackground()
        if backend.isCursorVisible {
            // The system reset the hide count (e.g. app switch); start over.
            hideCalls = 0
            backend.hideCursor()
            hideCalls = 1
        }
    }

    private func startWatching() {
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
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
                MainActor.assumeIsolated { self?.enforce() }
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

/// Real implementation: `CGDisplayHideCursor` plus the private
/// `SetsCursorInBackground` connection property. Missing private symbols just
/// mean the cursor stays visible.
@MainActor
public final class SystemCursorBackend: CursorBackend {
    public init() {}

    public var isCursorVisible: Bool {
        typealias IsVisible = @convention(c) () -> UInt32
        guard let handle = dlopen(nil, RTLD_NOW), let sym = dlsym(handle, "CGCursorIsVisible") else { return true }
        return unsafeBitCast(sym, to: IsVisible.self)() != 0
    }

    public func hideCursor() { CGDisplayHideCursor(CGMainDisplayID()) }
    public func showCursor() { CGDisplayShowCursor(CGMainDisplayID()) }

    public func allowControlInBackground() {
        typealias MainConnection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let handle = dlopen(nil, RTLD_NOW),
              let mainSym = dlsym(handle, "CGSMainConnectionID"),
              let setSym = dlsym(handle, "CGSSetConnectionProperty")
        else { return }
        let connection = unsafeBitCast(mainSym, to: MainConnection.self)()
        _ = unsafeBitCast(setSym, to: SetProperty.self)(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}
