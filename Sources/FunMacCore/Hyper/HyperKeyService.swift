import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation

/// Turns the chosen key into Hyper: remaps it to F19 with `hidutil`, then
/// watches F19 through an event tap and dispatches Hyper bindings.
///
/// Zero cost when Hyper is off: no tap, no timers, no observers, and no
/// `hidutil` change. Everything starts from `apply()` and stops from `turnOff`.
///
/// The mapping is applied on top of `settings.originalMapping`, the mapping
/// read before Hyper touched it. That value is stored before the first write,
/// so a crash leaves it behind for the next launch to restore.
@MainActor
@Observable
public final class HyperKeyService {
    /// Seconds without a tap event, while held, before the held state is checked.
    static let staleAfter: TimeInterval = 2

    /// Current settings. Written to `UserDefaults` on every change.
    public private(set) var settings: HyperKeySettings
    /// Whether the remap and the tap are running.
    public private(set) var isActive = false
    /// Whether Hyper may be applied. Set by `HyperKeyModule` from the registry:
    /// true only while the feature is installed and enabled. Settings can still
    /// change while this is false; they are applied when it becomes true.
    public private(set) var isAllowed: Bool
    /// Hyper is chosen but Accessibility is not granted, so nothing is applied.
    public private(set) var needsAccessibility = false
    /// Hyper is chosen but Input Monitoring is not granted. Without it macOS
    /// delivers no keyboard events to the tap, so the remapped key would do
    /// nothing at all. Nothing is applied until it is granted.
    public private(set) var needsInputMonitoring = false
    /// The last failure, shown in Settings. `nil` when the last action succeeded.
    public private(set) var errorMessage: String?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let hidutil: HidutilRunning
    @ObservationIgnored private let tapper: KeyEventTapping
    @ObservationIgnored private let trusted: () -> Bool
    @ObservationIgnored private let listenAccess: () -> Bool
    @ObservationIgnored private let requestListenAccess: () -> Void
    @ObservationIgnored private let claim: @MainActor (KeyCombo, String) throws -> HotkeyToken
    @ObservationIgnored private let release: @MainActor (HotkeyToken) -> Void
    @ObservationIgnored private let triggerIsDown: () -> Bool
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private let keyPoster: KeyPosting
    @ObservationIgnored private var tracker = HyperKeyTracker()
    @ObservationIgnored private var bindings: [UInt16: Binding] = [:]
    @ObservationIgnored private var lastEventAt: TimeInterval = 0
    @ObservationIgnored private var watchdog: Timer?
    @ObservationIgnored private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    private struct Binding {
        let owner: String
        let token: HotkeyToken
        let handler: @MainActor () -> Void
    }

    /// - Parameters:
    ///   - claim: Claims a combo in the shared `HotkeyRegistry`, so Hyper
    ///     bindings conflict with Carbon hotkeys. Does not register with Carbon.
    ///   - release: Releases a claim made by `claim`.
    ///   - trusted: Accessibility check. Must not prompt.
    ///   - triggerIsDown: Physical state of the trigger key, read from the system.
    ///   - isAllowed: Starts allowed or not. The app passes `false` and lets the
    ///     Hyper Key module allow it once the feature is enabled.
    ///   - keyPoster: Sends the key for a lone tap.
    public init(
        defaults: UserDefaults = .standard,
        hidutil: HidutilRunning = ProcessHidutilRunner(),
        tapper: KeyEventTapping = CGKeyEventTapper(),
        trusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        listenAccess: @escaping () -> Bool = { CGPreflightListenEventAccess() },
        requestListenAccess: @escaping () -> Void = { _ = CGRequestListenEventAccess() },
        claim: @escaping @MainActor (KeyCombo, String) throws -> HotkeyToken,
        release: @escaping @MainActor (HotkeyToken) -> Void,
        triggerIsDown: @escaping () -> Bool = {
            CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(HyperKeyTrigger.keyCode))
        },
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        isAllowed: Bool = true,
        keyPoster: KeyPosting = CGKeyPoster()
    ) {
        self.defaults = defaults
        self.hidutil = hidutil
        self.tapper = tapper
        self.trusted = trusted
        self.listenAccess = listenAccess
        self.requestListenAccess = requestListenAccess
        self.claim = claim
        self.release = release
        self.triggerIsDown = triggerIsDown
        self.now = now
        self.isAllowed = isAllowed
        self.keyPoster = keyPoster
        settings = HyperKeySettings.load(from: defaults)
        tracker = HyperKeyTracker(tapKeyCode: settings.tapAction.keyCode)
    }

    // MARK: Settings

    /// Chooses the Hyper key, or `nil` to turn Hyper off and restore the keys.
    public func setKey(_ key: HyperKeyKey?) {
        settings.key = key
        persist()
        if key == nil {
            turnOff()
        } else {
            apply()
        }
    }

    /// Turns Hyper off and puts the original keys back.
    public func restoreOriginalKeys() {
        setKey(nil)
    }

    public func setIncludeShift(_ on: Bool) {
        guard settings.includeShift != on else { return }
        settings.includeShift = on
        persist()
        rebindAll()
    }

    public func setReplaceWithGlyph(_ on: Bool) {
        guard settings.replaceWithGlyph != on else { return }
        settings.replaceWithGlyph = on
        persist()
    }

    /// Chooses what a lone tap of the Hyper key sends. `.none` sends nothing.
    public func setTapAction(_ action: HyperKeyTapAction) {
        guard settings.tapAction != action else { return }
        settings.tapAction = action
        persist()
        tracker.setTapKeyCode(action.keyCode)
    }

    // MARK: Lifecycle

    /// Restores a mapping left behind by a crash, before any module starts.
    /// It does nothing when no mapping was left behind, so it costs nothing
    /// on a clean launch. The app calls it before registering modules, so a
    /// module that starts afterwards applies Hyper on top of the restored mapping.
    public func recoverMappingAtLaunch() {
        restoreMapping()
    }

    /// Allows or forbids Hyper. Allowing applies the saved key, if any.
    /// Forbidding stops the tap and restores the original keys, and keeps the
    /// chosen key, so the next allow applies it again.
    public func setAllowed(_ allowed: Bool) {
        isAllowed = allowed
        if allowed {
            apply()
        } else {
            stopTap()
            isActive = false
            needsAccessibility = false
            needsInputMonitoring = false
            restoreMapping()
        }
    }

    /// Runs once at launch. Applies Hyper if it is on. If Hyper is off but a
    /// mapping was left behind by a crash, restores that mapping.
    public func reconcileAtLaunch() {
        if settings.key == nil {
            restoreMapping()
        } else {
            apply()
        }
    }

    /// Called when the app becomes active. Applies Hyper once Accessibility is granted.
    public func refreshPermission() {
        guard settings.key != nil else { return }
        if isActive, trusted(), listenAccess() { return }
        apply()
    }

    /// Called on quit. Restores the original keys but keeps the choice, so
    /// the next launch applies Hyper again.
    public func shutdown() {
        stopTap()
        isActive = false
        restoreMapping()
    }

    // MARK: Bindings

    /// Claims a Hyper binding for `keyCode` and runs `handler` when Hyper + that key
    /// is pressed. The claim conflicts with Carbon hotkeys on the same chord.
    /// Dispatch only happens while Hyper is active.
    ///
    /// - Throws: `HotkeyError.conflict(owner:)` when the chord is already claimed.
    public func bind(keyCode: UInt16, owner: String, handler: @escaping @MainActor () -> Void) throws -> HotkeyToken {
        let token = try claim(chord(for: keyCode), owner)
        bindings[keyCode] = Binding(owner: owner, token: token, handler: handler)
        tracker.setBoundKeyCodes(Set(bindings.keys))
        return token
    }

    /// Releases a binding made by `bind`.
    public func unbind(_ token: HotkeyToken) {
        guard let entry = bindings.first(where: { $0.value.token == token }) else { return }
        bindings[entry.key] = nil
        release(token)
        tracker.setBoundKeyCodes(Set(bindings.keys))
    }

    // MARK: Apply and restore

    private func apply() {
        guard isAllowed else { return }
        guard let key = settings.key else { return }
        guard trusted() else {
            // Keep the keyboard normal until Accessibility is granted.
            needsAccessibility = true
            isActive = false
            stopTap()
            restoreMapping()
            return
        }
        needsAccessibility = false

        guard listenAccess() else {
            // Without Input Monitoring the tap never sees the trigger, so the
            // remap would leave the key dead. Keep the keys normal and ask.
            needsInputMonitoring = true
            isActive = false
            stopTap()
            restoreMapping()
            requestListenAccess()
            return
        }
        needsInputMonitoring = false

        if settings.originalMapping == nil {
            guard let current = readMapping() else { return }
            // Store the original before the first write, so a crash can restore it.
            settings.originalMapping = current
            persist()
        }

        guard writeMapping(key) else { return }
        if !isActive {
            guard startTap() else {
                restoreMapping()
                isActive = false
                return
            }
        }
        isActive = true
        errorMessage = nil
    }

    private func turnOff() {
        stopTap()
        isActive = false
        needsAccessibility = false
        needsInputMonitoring = false
        errorMessage = nil
        restoreMapping()
    }

    private func readMapping() -> [HyperKeyMapping.Entry]? {
        switch hidutil.run(["property", "--get", HyperKeyMapping.propertyName]) {
        case .success(let output):
            if let entries = HyperKeyMapping.parseGetOutput(output) {
                return entries
            }
            errorMessage = "Could not read the current keyboard mapping, so Hyper Key was not turned on."
        case .failure(let error):
            errorMessage = "Could not read the current keyboard mapping (\(Self.describe(error)))."
        }
        return nil
    }

    private func writeMapping(_ key: HyperKeyKey) -> Bool {
        let json = HyperKeyMapping.hidutilJSON(hyperKey: key, existing: settings.originalMapping ?? [])
        if setMapping(json) { return true }
        return false
    }

    /// Writes the original mapping back. On failure it is kept, so the next
    /// launch retries.
    private func restoreMapping() {
        guard let original = settings.originalMapping else { return }
        if setMapping(HyperKeyMapping.restoreJSON(original: original)) {
            settings.originalMapping = nil
            persist()
        }
    }

    private func setMapping(_ json: String) -> Bool {
        switch hidutil.run(["property", "--set", json]) {
        case .success:
            return true
        case .failure(let error):
            errorMessage = "Could not change the keyboard mapping (\(Self.describe(error)))."
            return false
        }
    }

    // MARK: Tap

    private func startTap() -> Bool {
        do {
            try tapper.start { [weak self] event in
                MainActor.assumeIsolated {
                    self?.handleTap(event) ?? .pass
                }
            }
        } catch {
            errorMessage = "Could not start the Hyper Key keyboard tap. Check Accessibility, then try again."
            return false
        }
        _ = tracker.handle(.reset)
        tracker.setBoundKeyCodes(Set(bindings.keys))
        installObservers()
        return true
    }

    private func stopTap() {
        tapper.stop()
        _ = tracker.handle(.reset)
        stopWatchdog()
        removeObservers()
    }

    /// Maps one tap event to a tracker input, applies the decision, and returns the tap response.
    private func handleTap(_ event: KeyTapEvent) -> KeyTapResponse {
        lastEventAt = now()
        let input: HyperKeyTracker.Input
        switch event {
        case .keyDown(let keyCode):
            input = keyCode == HyperKeyTrigger.keyCode ? .hyperDown : .keyDown(keyCode)
        case .keyUp(let keyCode):
            input = keyCode == HyperKeyTrigger.keyCode ? .hyperUp : .keyUp(keyCode)
        case .flagsChanged:
            input = .flagsChanged(hyperKeyDown: tracker.isHeld ? triggerIsDown() : true)
        case .tapDisabled:
            input = .reset
        }

        let decision = tracker.handle(input)
        if tracker.isHeld {
            startWatchdog()
        } else {
            stopWatchdog()
        }

        switch decision {
        case .swallow:
            return .drop
        case .dispatch(let keyCode):
            if let handler = bindings[keyCode]?.handler {
                // Run after the callback returns. A handler may stop or restart the tap.
                Task { @MainActor in handler() }
            }
            return .drop
        case .emitTap(let keyCode):
            // Post after the callback returns, so the posted keys do not re-enter the tap.
            Task { @MainActor [keyPoster] in keyPoster.post(keyCode: keyCode) }
            return .drop
        case .passThroughWithFlags:
            return .passAddingFlags(HyperChord.flags(includeShift: settings.includeShift))
        case .passThrough:
            return .pass
        }
    }

    // MARK: Watchdog and observers

    private func startWatchdog() {
        guard watchdog == nil else { return }
        watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchdogTick() }
        }
    }

    private func stopWatchdog() {
        watchdog?.invalidate()
        watchdog = nil
    }

    /// Clears held state when the trigger has gone quiet and is no longer
    /// physically down. A long hold with the key still down is kept.
    func watchdogTick() {
        guard tracker.isHeld else {
            stopWatchdog()
            return
        }
        guard now() - lastEventAt >= Self.staleAfter else { return }
        if !triggerIsDown() {
            resetHeldState()
        }
    }

    private func resetHeldState() {
        _ = tracker.handle(.reset)
        stopWatchdog()
    }

    private func installObservers() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let app = NotificationCenter.default
        let registrations: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.didWakeNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification),
            (app, NSApplication.didResignActiveNotification),
        ]
        observers = registrations.map { center, name in
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resetHeldState() }
            }
            return (center, token)
        }
    }

    private func removeObservers() {
        for (center, token) in observers {
            center.removeObserver(token)
        }
        observers = []
    }

    // MARK: Helpers

    private func chord(for keyCode: UInt16) -> KeyCombo {
        KeyCombo(
            keyCode: UInt32(keyCode),
            modifiers: HyperChord.carbonModifiers(includeShift: settings.includeShift)
        )
    }

    private func rebindAll() {
        for (keyCode, binding) in bindings {
            do {
                let token = try claim(chord(for: keyCode), binding.owner)
                release(binding.token)
                bindings[keyCode] = Binding(owner: binding.owner, token: token, handler: binding.handler)
            } catch {
                errorMessage = "A Hyper binding by \(binding.owner) could not move to the new chord because it is in use."
            }
        }
        tracker.setBoundKeyCodes(Set(bindings.keys))
    }

    private func persist() {
        settings.save(to: defaults)
    }

    private static func describe(_ error: HidutilError) -> String {
        switch error {
        case .launchFailed(let message):
            message
        case .failed(let status, let output):
            "status \(status): \(output.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
    }
}
