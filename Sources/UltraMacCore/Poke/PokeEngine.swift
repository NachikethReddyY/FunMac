import AppKit
import Observation

@Observable
@MainActor
public final class PokeState {
    public var position: CGPoint = .zero
    public var tapCount: Int = 0
    public var intensity: Double = 0
    fileprivate(set) var impacts = ImpactBurstBuffer()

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
    private var impactExpiry: Task<Void, Never>?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var pollTimer: Timer?

    public var isMonitoring: Bool { globalMonitor != nil || localMonitor != nil || pollTimer != nil }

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
        // System UI such as the Cmd-Tab switcher swallows mouse-move events, so
        // also follow the pointer by polling its position.
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let location = NSEvent.mouseLocation
                if location != self.state.position { self.state.position = location }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    public func stop() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        pollTimer?.invalidate()
        pollTimer = nil
        impactExpiry?.cancel()
        impactExpiry = nil
        state.impacts = ImpactBurstBuffer()
        overlays.hide(id: Self.overlayID)
        cursorHider?.show()
    }

    public func handleClick(at position: CGPoint) {
        state.position = position
        state.intensity = clickRate.record(at: clock())
        state.tapCount &+= 1
        if settings().flashes {
            addImpact(at: position, clicksInLastSecond: clickRate.clicksInLastSecond)
        }
        onClick()
    }

    private func addImpact(at position: CGPoint, clicksInLastSecond: Int) {
        let level = ImpactEffectPlanner.level(clicksInLastSecond: clicksInLastSecond)
        guard level != .none else { return }

        let now = ContinuousClock.now
        state.impacts.removeExpired(at: now)
        state.impacts.append(ImpactBurst(
            id: state.tapCount,
            position: position,
            createdAt: now,
            level: level,
            word: ImpactEffectPlanner.word(clicksInLastSecond: clicksInLastSecond)
        ))

        // A single task expires the whole buffer even when clicking stops.
        guard impactExpiry == nil else { return }
        impactExpiry = Task { [weak self] in
            guard !Task.isCancelled else { return }
            while let deadline = self?.state.impacts.bursts.first?.expiresAt {
                do {
                    try await ContinuousClock().sleep(until: deadline)
                    try Task.checkCancellation()
                } catch {
                    return
                }
                self?.state.impacts.removeExpired(at: .now)
            }
            self?.impactExpiry = nil
        }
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
