import AppKit
import ApplicationServices

/// Watches the front app's focused field for changes. Only events pass through
/// here: no text is ever read.
@MainActor
public final class FocusObserver: FieldObserving {
    private nonisolated static let timeout: Float = 0.15
    private static let scrollInterval = Duration.milliseconds(100)
    private static let applicationNotifications = [
        kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification,
    ]
    private static let elementNotifications = [
        kAXValueChangedNotification, kAXSelectedTextChangedNotification, kAXUIElementDestroyedNotification,
    ]
    private static let windowNotifications = [kAXMovedNotification, kAXResizedNotification]

    private let ownPID: pid_t
    private let workspace: NSWorkspace
    private let center: NotificationCenter

    private var handler: (@MainActor (FieldEvent) -> Void)?
    private var tokens: [NSObjectProtocol] = []
    private var scrollMonitor: Any?
    private var mouseMonitor: Any?
    /// Element lookups wait on the other app, so they stay off the main thread.
    private let queue = DispatchQueue(label: "app.funmac.writing.ax.observer", qos: .userInitiated)
    /// Raised whenever a lookup still running has gone out of date.
    private var lookup = 0
    private var lastScroll: ContinuousClock.Instant?
    private var observer: AXObserver?
    private var application: AXUIElement?
    private var element: AXUIElement?
    private var window: AXUIElement?

    public init(ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
                workspace: NSWorkspace = .shared, notificationCenter: NotificationCenter? = nil) {
        self.ownPID = ownPID
        self.workspace = workspace
        center = notificationCenter ?? workspace.notificationCenter
    }

    isolated deinit { stop() }

    /// Attaches to the app already in front without sending an event for it.
    public func start(_ handler: @escaping @MainActor (FieldEvent) -> Void) {
        stop()
        self.handler = handler
        let names: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
        ]
        tokens = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.frontAppChanged() }
            }
        }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
            MainActor.assumeIsolated { self?.scrolled() }
        }
        // A scrollbar drag sends no scroll or selection event. When it ends, a
        // look at the field shows whether the visible text moved.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            MainActor.assumeIsolated { self?.handler?(.selectionChanged) }
        }
        attach()
    }

    public func stop() {
        handler = nil
        tokens.forEach(center.removeObserver)
        tokens.removeAll()
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = nil
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        lastScroll = nil
        detach()
    }

    private func frontAppChanged() {
        guard handler != nil else { return }
        detach()
        attach()
        handler?(.appChanged)
    }

    private func scrolled() {
        let now = ContinuousClock.now
        if let lastScroll, now - lastScroll < Self.scrollInterval { return }
        lastScroll = now
        handler?(.scrolled)
    }

    // MARK: Accessibility

    private func attach() {
        guard AXIsProcessTrusted(), let app = workspace.frontmostApplication,
              app.processIdentifier != ownPID,
              WritingAppRules.access(bundleID: app.bundleIdentifier) != .blocked
        else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let owner = Unmanaged<FocusObserver>.fromOpaque(refcon).takeUnretainedValue()
            let name = notification as String
            // The observer's source is on the main run loop.
            MainActor.assumeIsolated { owner.receive(name) }
        }
        guard AXObserverCreate(app.processIdentifier, callback, &created) == .success, let created else { return }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, Self.timeout)
        observer = created
        application = root
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
        add(Self.applicationNotifications, to: root)
        followFocus()
    }

    private func detach() {
        lookup += 1
        guard let observer else { return }
        remove(Self.elementNotifications, from: element)
        remove(Self.windowNotifications, from: window)
        remove(Self.applicationNotifications, from: application)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        self.observer = nil
        application = nil
        element = nil
        window = nil
    }

    /// Moves the per-field and per-window observations to whatever has the focus now.
    private func followFocus() {
        guard let application else { return }
        remove(Self.elementNotifications, from: element)
        remove(Self.windowNotifications, from: window)
        element = nil
        window = nil
        lookup += 1
        let job = lookup
        let root = AXHandle(application)
        Task { [weak self, queue] in
            let found = await Self.focused(in: root, on: queue)
            // Stopped, switched apps or moved again while the app was answering.
            guard let self, job == lookup else { return }
            element = found.element?.element
            window = found.window?.element
            add(Self.elementNotifications, to: element)
            add(Self.windowNotifications, to: window)
        }
    }

    private nonisolated static func focused(
        in application: AXHandle, on queue: DispatchQueue
    ) async -> (element: AXHandle?, window: AXHandle?) {
        await withCheckedContinuation { continuation in
            queue.async {
                let element = AXCalls.element(application.element, kAXFocusedUIElementAttribute, timeout: Self.timeout)
                let window = element.flatMap { AXCalls.element($0, kAXWindowAttribute, timeout: Self.timeout) }
                    ?? AXCalls.element(application.element, kAXFocusedWindowAttribute, timeout: Self.timeout)
                continuation.resume(returning: (element.map { AXHandle($0) }, window.map { AXHandle($0) }))
            }
        }
    }

    private func add(_ names: [String], to target: AXUIElement?) {
        guard let observer, let target else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for name in names {
            // A hung app would cost the whole timeout for every notification.
            if AXObserverAddNotification(observer, target, name as CFString, refcon) == .cannotComplete { return }
        }
    }

    private func remove(_ names: [String], from target: AXUIElement?) {
        guard let observer, let target else { return }
        for name in names {
            if AXObserverRemoveNotification(observer, target, name as CFString) == .cannotComplete { return }
        }
    }

    private func receive(_ notification: String) {
        guard handler != nil else { return }
        switch notification {
        case kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification,
             kAXUIElementDestroyedNotification:
            followFocus()
            handler?(.focusChanged)
        case kAXValueChangedNotification:
            handler?(.valueChanged)
        case kAXSelectedTextChangedNotification:
            handler?(.selectionChanged)
        case kAXMovedNotification, kAXResizedNotification:
            handler?(.windowChanged)
        default:
            break
        }
    }
}
