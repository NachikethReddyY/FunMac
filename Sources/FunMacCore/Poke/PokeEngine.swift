import AppKit
import Observation

@Observable
@MainActor
public final class PokeState {
    public var position: CGPoint = .zero
    public var tapCount: Int = 0
    public var intensity: Double = 0

    public init() {}
}

@MainActor
public final class PokeEngine {
    public static let overlayID = "funmac.poke.pointer"

    public let state = PokeState()
    private let overlays: OverlayServing
    private let settings: () -> PokeSettings
    private let clock: () -> TimeInterval
    private let onClick: () -> Void
    private let cursorHider: CursorHiding?
    private var clickRate = ClickRateTracker()
    private var globalMonitor: Any?
    private var localMonitor: Any?

    public var isMonitoring: Bool { globalMonitor != nil || localMonitor != nil }

    public convenience init(overlays: OverlayServing, settings: @escaping () -> PokeSettings) {
        self.init(overlays: overlays, settings: settings, onClick: {})
    }

    init(
        overlays: OverlayServing,
        settings: @escaping () -> PokeSettings,
        clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        cursorHider: CursorHiding? = nil,
        onClick: @escaping () -> Void
    ) {
        self.cursorHider = cursorHider
        self.overlays = overlays
        self.settings = settings
        self.clock = clock
        self.onClick = onClick
    }

    public func start() {
        guard !isMonitoring else { return }
        state.position = NSEvent.mouseLocation
        cursorHider?.hide()
        overlays.show(id: Self.overlayID, level: .aboveApps) { [state, settings] screen in
            PokePointerView(state: state, screen: screen, settings: settings)
        }
        let mask: NSEvent.EventTypeMask = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
        ]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            Task { @MainActor in self?.receive(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            Task { @MainActor in self?.receive(event) }
            return event
        }
    }

    public func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        overlays.hide(id: Self.overlayID)
        cursorHider?.show()
    }

    public func handleClick(at position: CGPoint) {
        state.position = position
        state.intensity = clickRate.record(at: clock())
        state.tapCount &+= 1
        onClick()
    }

    private func receive(_ event: NSEvent) {
        guard isMonitoring else { return }
        state.position = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            handleClick(at: state.position)
        default:
            break
        }
    }
}
