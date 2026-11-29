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
    private var clickRate = ClickRateTracker()
    private var globalMonitor: Any?
    private var localMonitor: Any?

    public var isMonitoring: Bool { globalMonitor != nil || localMonitor != nil }

    public convenience init(overlays: OverlayServing, settings: @escaping () -> PokeSettings) {
        self.init(overlays: overlays, settings: settings, clock: { ProcessInfo.processInfo.systemUptime })
    }

    init(overlays: OverlayServing, settings: @escaping () -> PokeSettings, clock: @escaping () -> TimeInterval) {
        self.overlays = overlays
        self.settings = settings
        self.clock = clock
    }

    public func start() {
        guard !isMonitoring else { return }
        state.position = NSEvent.mouseLocation
        overlays.show(id: Self.overlayID, level: .aboveApps) { [state, settings] screen in
            PokePointerView(state: state, screen: screen, settings: settings())
        }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown]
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
    }

    public func handleClick(at position: CGPoint) {
        state.position = position
        state.intensity = clickRate.record(at: clock())
        state.tapCount &+= 1
    }

    private func receive(_ event: NSEvent) {
        state.position = NSEvent.mouseLocation
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            handleClick(at: state.position)
        }
    }
}
