import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import UltraMacCore

/// Fake `hidutil`. `current` is what `--get` returns; `--set` replaces it.
private final class FakeHidutil: HidutilRunning {
    var current = "(null)"
    var failGet = false
    var failSet = false
    private(set) var setArguments: [String] = []
    private(set) var getCount = 0
    /// Called with the mapping just before each `--set`, to check write order.
    var beforeSet: ((String) -> Void)?

    func run(_ arguments: [String]) -> Result<String, HidutilError> {
        if arguments.count >= 2, arguments[1] == "--get" {
            getCount += 1
            if failGet { return .failure(.failed(status: 1, output: "denied")) }
            return .success(current)
        }
        let json = arguments.last ?? ""
        beforeSet?(json)
        setArguments.append(json)
        if failSet { return .failure(.failed(status: 1, output: "denied")) }
        current = json
        return .success("")
    }

    var lastSet: String? { setArguments.last }
}

private final class FakeKeyTapper: KeyEventTapping {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var handler: ((KeyTapEvent) -> KeyTapResponse)?
    var startError: Error?

    func start(handler: @escaping (KeyTapEvent) -> KeyTapResponse) throws {
        startCount += 1
        if let startError { throw startError }
        self.handler = handler
    }

    func stop() {
        stopCount += 1
        handler = nil
    }

    func send(_ event: KeyTapEvent) -> KeyTapResponse? {
        handler?(event)
    }
}

private final class Counter {
    var count = 0
}

private final class Flag {
    var value: Bool
    init(_ value: Bool) { self.value = value }
}

/// Records each synthetic key posted for a lone tap.
@MainActor
private final class FakeKeyPoster: KeyPosting {
    private(set) var posted: [UInt16] = []
    func post(keyCode: UInt16) { posted.append(keyCode) }
}

private final class Clock {
    var now: TimeInterval = 1_000
}

private let pKey: UInt16 = 35
private let cKey: UInt16 = 8
private let f19: UInt16 = HyperKeyTrigger.keyCode

private let f19Entry = #"{"HIDKeyboardModifierMappingDst":30064771182"#

@MainActor
private struct Harness {
    let defaults: UserDefaults
    let hidutil = FakeHidutil()
    let tapper = FakeKeyTapper()
    let registry = HotkeyRegistry()
    let trusted = Flag(true)
    let listen = Flag(true)
    let listenRequests = Counter()
    let triggerDown = Flag(false)
    let clock = Clock()
    let poster = FakeKeyPoster()
    let service: HyperKeyService

    init(storedSettings: HyperKeySettings? = nil, isAllowed: Bool = true) {
        let name = "HyperKeyServiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        self.defaults = defaults
        storedSettings?.save(to: defaults)
        let registry = self.registry
        service = HyperKeyService(
            defaults: defaults,
            hidutil: hidutil,
            tapper: tapper,
            trusted: { [trusted] in trusted.value },
            listenAccess: { [listen] in listen.value },
            requestListenAccess: { [listenRequests] in listenRequests.count += 1 },
            claim: { combo, owner in try registry.claim(combo, owner: owner) },
            release: { token in registry.release(token) },
            triggerIsDown: { [triggerDown] in triggerDown.value },
            now: { [clock] in clock.now },
            isAllowed: isAllowed,
            keyPoster: poster
        )
    }

    /// Lets Tasks queued by the tap dispatch run.
    func settle() async {
        await Task.yield()
        await Task.yield()
    }
}

// MARK: Apply and restore

@MainActor
@Test func enablingAppliesRemapAndStartsTap() {
    let h = Harness()
    h.hidutil.current = #"{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771180,"HIDKeyboardModifierMappingDst":30064771181}]}"#
    h.service.setKey(.capsLock)

    #expect(h.service.isActive)
    #expect(h.tapper.startCount == 1)
    let applied = h.hidutil.lastSet ?? ""
    #expect(applied.contains(f19Entry))
    #expect(applied.contains("30064771180"), "unrelated remap must be kept")
    #expect(h.service.settings.originalMapping?.count == 1)
    #expect(h.service.errorMessage == nil)
}

@Test @MainActor func originalMappingIsStoredBeforeFirstWrite() {
    let h = Harness()
    let stored = Flag(false)
    h.hidutil.beforeSet = { _ in
        stored.value = HyperKeySettings.load(from: h.defaults).originalMapping != nil
    }
    h.service.setKey(.capsLock)
    #expect(stored.value, "original mapping must be persisted before the remap is written")
}

@Test @MainActor func settingNoneRestoresOriginalAndStopsTap() {
    let h = Harness()
    h.service.setKey(.capsLock)
    h.service.setKey(nil)

    #expect(h.hidutil.lastSet == HyperKeyMapping.restoreJSON(original: []))
    #expect(!h.service.isActive)
    #expect(h.tapper.stopCount >= 1)
    #expect(h.service.settings.originalMapping == nil)
    #expect(h.service.settings.key == nil)
}

@Test @MainActor func changingKeyReplacesTheRemapInsteadOfStackingIt() {
    let h = Harness()
    h.service.setKey(.capsLock)
    h.service.setKey(.rightCommand)

    let applied = h.hidutil.lastSet ?? ""
    #expect(applied.contains(String(HyperKeyKey.rightCommand.hidUsage)))
    #expect(!applied.contains(String(HyperKeyKey.capsLock.hidUsage)))
    #expect(h.tapper.startCount == 1, "tap is kept, not started twice")
}

@Test @MainActor func withoutAccessibilityNothingIsAppliedUntilGranted() {
    let h = Harness()
    h.trusted.value = false
    h.service.setKey(.capsLock)

    #expect(h.hidutil.setArguments.isEmpty)
    #expect(h.tapper.startCount == 0)
    #expect(h.service.needsAccessibility)
    #expect(h.service.settings.key == .capsLock, "the choice is kept")

    h.trusted.value = true
    h.service.refreshPermission()
    #expect(h.service.isActive)
    #expect(!h.service.needsAccessibility)
}

@Test @MainActor func tapFailureRestoresTheKeyboard() {
    let h = Harness()
    h.tapper.startError = KeyEventTapperError.tapCreationFailed
    h.service.setKey(.capsLock)

    #expect(!h.service.isActive)
    #expect(h.hidutil.lastSet == HyperKeyMapping.restoreJSON(original: []))
    #expect(h.service.errorMessage != nil)
    #expect(h.service.settings.originalMapping == nil)
}

@Test @MainActor func unreadableMappingIsNeverOverwritten() {
    let h = Harness()
    h.hidutil.current = "not a mapping {"
    h.service.setKey(.capsLock)

    #expect(h.hidutil.setArguments.isEmpty)
    #expect(!h.service.isActive)
    #expect(h.service.errorMessage != nil)
}

@Test @MainActor func failedReadLeavesKeysAlone() {
    let h = Harness()
    h.hidutil.failGet = true
    h.service.setKey(.capsLock)

    #expect(h.hidutil.setArguments.isEmpty)
    #expect(!h.service.isActive)
    #expect(h.service.errorMessage != nil)
}

@Test @MainActor func failedRestoreKeepsOriginalForNextLaunch() {
    let h = Harness()
    h.service.setKey(.capsLock)
    h.hidutil.failSet = true
    h.service.setKey(nil)

    #expect(h.service.settings.originalMapping != nil, "kept so the next launch can retry")
    #expect(h.service.errorMessage != nil)
}

// MARK: Launch, crash recovery, quit

@Test @MainActor func launchWithHyperOffRestoresStaleMapping() {
    let original = [HyperKeyMapping.Entry(src: 7, dst: 8)]
    let h = Harness(storedSettings: HyperKeySettings(key: nil, originalMapping: original))
    h.service.reconcileAtLaunch()

    #expect(h.hidutil.lastSet == HyperKeyMapping.restoreJSON(original: original))
    #expect(h.service.settings.originalMapping == nil)
    #expect(h.tapper.startCount == 0)
}

@Test @MainActor func launchWithHyperOnAppliesAgain() {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock))
    h.service.reconcileAtLaunch()

    #expect(h.hidutil.lastSet?.contains(f19Entry) == true)
    #expect(h.service.isActive)
}

@Test @MainActor func zeroCostWhenHyperIsOff() {
    let h = Harness()
    h.service.reconcileAtLaunch()
    h.service.refreshPermission()

    #expect(h.hidutil.getCount == 0)
    #expect(h.hidutil.setArguments.isEmpty)
    #expect(h.tapper.startCount == 0)
    #expect(!h.service.isActive)
}

@Test @MainActor func shutdownRestoresButKeepsTheChoice() {
    let h = Harness()
    h.service.setKey(.capsLock)
    h.service.shutdown()

    #expect(h.hidutil.lastSet == HyperKeyMapping.restoreJSON(original: []))
    #expect(!h.service.isActive)
    #expect(h.service.settings.key == .capsLock)
    #expect(h.service.settings.originalMapping == nil)
}

// MARK: Tap behaviour

@Test @MainActor func boundHyperChordDispatchesAndIsSwallowed() async {
    let h = Harness()
    let fired = Flag(false)
    h.service.setKey(.capsLock)
    _ = try? h.service.bind(keyCode: pKey, owner: "Test") { fired.value = true }

    #expect(h.tapper.send(.keyDown(f19)) == .drop)
    #expect(h.tapper.send(.keyDown(pKey)) == .drop)
    await h.settle()
    #expect(fired.value)
    #expect(h.tapper.send(.keyUp(pKey)) == .drop)
}

@Test @MainActor func unboundHyperChordPassesThroughWithFlags() {
    let h = Harness()
    h.service.setKey(.capsLock)
    _ = h.tapper.send(.keyDown(f19))

    #expect(h.tapper.send(.keyDown(cKey)) == .passAddingFlags(HyperChord.flags(includeShift: true)))
    #expect(h.tapper.send(.keyUp(cKey)) == .passAddingFlags(HyperChord.flags(includeShift: true)))
}

@Test @MainActor func keysWithoutHyperPassUnchanged() {
    let h = Harness()
    h.service.setKey(.capsLock)
    #expect(h.tapper.send(.keyDown(pKey)) == .pass)
    #expect(h.tapper.send(.keyDown(cKey)) == .pass)
}

@Test @MainActor func releasingTriggerWithoutKeyUpIsRecoveredByModifierEvent() {
    let h = Harness()
    h.service.setKey(.capsLock)
    _ = h.tapper.send(.keyDown(f19))
    h.triggerDown.value = false
    _ = h.tapper.send(.flagsChanged)

    #expect(h.tapper.send(.keyDown(cKey)) == .pass)
}

@Test @MainActor func modifierTapWhileTriggerHeldKeepsHold() {
    let h = Harness()
    h.service.setKey(.capsLock)
    _ = h.tapper.send(.keyDown(f19))
    h.triggerDown.value = true
    _ = h.tapper.send(.flagsChanged)

    #expect(h.tapper.send(.keyDown(cKey)) == .passAddingFlags(HyperChord.flags(includeShift: true)))
}

@Test @MainActor func watchdogClearsStaleHoldWhenTriggerIsUp() {
    let h = Harness()
    h.service.setKey(.capsLock)
    _ = h.tapper.send(.keyDown(f19))
    h.clock.now += 3
    h.triggerDown.value = false
    h.service.watchdogTick()

    #expect(h.tapper.send(.keyDown(cKey)) == .pass)
}

@Test @MainActor func watchdogKeepsLongHoldWhenTriggerIsStillDown() {
    let h = Harness()
    h.service.setKey(.capsLock)
    _ = h.tapper.send(.keyDown(f19))
    h.clock.now += 3
    h.triggerDown.value = true
    h.service.watchdogTick()

    #expect(h.tapper.send(.keyDown(cKey)) == .passAddingFlags(HyperChord.flags(includeShift: true)))
}

@Test @MainActor func tapDisabledClearsHeldState() {
    let h = Harness()
    h.service.setKey(.capsLock)
    _ = h.tapper.send(.keyDown(f19))

    #expect(h.tapper.send(.tapDisabled) == .pass)
    #expect(h.tapper.send(.keyDown(cKey)) == .pass)
}

@Test @MainActor func shiftFlagFollowsIncludeShift() {
    let h = Harness()
    h.service.setKey(.capsLock)
    h.service.setIncludeShift(false)
    _ = h.tapper.send(.keyDown(f19))

    #expect(h.tapper.send(.keyDown(cKey)) == .passAddingFlags(HyperChord.flags(includeShift: false)))
}

// MARK: Bindings and registry

@Test @MainActor func bindingConflictsWithCarbonHotkeyOnSameChord() {
    let h = Harness()
    let carbon = KeyCombo(keyCode: UInt32(pKey), modifiers: HyperChord.carbonModifiers(includeShift: true))
    _ = try? h.registry.claim(carbon, owner: "Carbon Owner")

    #expect {
        _ = try h.service.bind(keyCode: pKey, owner: "Hyper") {}
    } throws: { error in
        guard case .conflict(let owner) = error as? HotkeyError else { return false }
        return owner == "Carbon Owner"
    }
}

@Test @MainActor func unbindReleasesTheChord() throws {
    let h = Harness()
    let token = try h.service.bind(keyCode: pKey, owner: "Hyper") {}
    h.service.unbind(token)

    let combo = KeyCombo(keyCode: UInt32(pKey), modifiers: HyperChord.carbonModifiers(includeShift: true))
    let reclaimed = try h.registry.claim(combo, owner: "Other")
    #expect(reclaimed.combo == combo)
}

@Test @MainActor func changingIncludeShiftMovesBindingsToNewChord() throws {
    let h = Harness()
    _ = try h.service.bind(keyCode: pKey, owner: "Hyper") {}
    h.service.setIncludeShift(false)

    let withShift = KeyCombo(keyCode: UInt32(pKey), modifiers: HyperChord.carbonModifiers(includeShift: true))
    let withoutShift = KeyCombo(keyCode: UInt32(pKey), modifiers: HyperChord.carbonModifiers(includeShift: false))
    #expect(throws: HotkeyError.self) { _ = try h.registry.claim(withoutShift, owner: "Other") }
    #expect(try h.registry.claim(withShift, owner: "Other").combo == withShift)
}

@Test @MainActor func glyphSettingPersists() {
    let h = Harness()
    h.service.setReplaceWithGlyph(false)
    #expect(HyperKeySettings.load(from: h.defaults).replaceWithGlyph == false)
}

// MARK: Allowed (feature installed and enabled)

@Test @MainActor func notAllowedAppliesNothingUntilAllowed() {
    let h = Harness(isAllowed: false)
    h.service.setKey(.capsLock)

    #expect(h.hidutil.setArguments.isEmpty)
    #expect(h.tapper.startCount == 0)
    #expect(!h.service.isActive)
    #expect(h.service.settings.key == .capsLock, "the choice is kept while not allowed")

    h.service.setAllowed(true)
    #expect(h.service.isActive)
    #expect(h.hidutil.lastSet?.contains(f19Entry) == true)
}

@Test @MainActor func disallowingRestoresKeysAndKeepsTheChoice() {
    let h = Harness()
    h.service.setKey(.capsLock)
    h.service.setAllowed(false)

    #expect(h.hidutil.lastSet == HyperKeyMapping.restoreJSON(original: []))
    #expect(h.tapper.stopCount >= 1)
    #expect(!h.service.isActive)
    #expect(!h.service.isAllowed)
    #expect(h.service.settings.key == .capsLock)
    #expect(h.service.settings.originalMapping == nil)
}

@Test @MainActor func recoveryAtLaunchRestoresStaleMappingWithoutApplying() {
    let original = [HyperKeyMapping.Entry(src: 7, dst: 8)]
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock, originalMapping: original), isAllowed: false)
    h.service.recoverMappingAtLaunch()

    #expect(h.hidutil.lastSet == HyperKeyMapping.restoreJSON(original: original))
    #expect(h.service.settings.originalMapping == nil)
    #expect(h.hidutil.setArguments.count == 1, "recovery only restores, it does not apply Hyper")
    #expect(h.tapper.startCount == 0)
}

@Test @MainActor func recoveryAtLaunchIsFreeWhenNothingWasLeftBehind() {
    let h = Harness(isAllowed: false)
    h.service.recoverMappingAtLaunch()
    #expect(h.hidutil.getCount == 0)
    #expect(h.hidutil.setArguments.isEmpty)
}

// MARK: Tap alone

@Test @MainActor func tapAloneSendsTheChosenKeyOnRelease() async {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock, tapAction: .escape))
    h.service.setKey(.capsLock)

    #expect(h.tapper.send(.keyDown(f19)) == .drop)
    #expect(h.tapper.send(.keyUp(f19)) == .drop)
    await h.settle()
    #expect(h.poster.posted == [53])
}

@Test @MainActor func tapWithAnotherKeyDoesNotSend() async {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock, tapAction: .escape))
    h.service.setKey(.capsLock)

    _ = h.tapper.send(.keyDown(f19))
    #expect(h.tapper.send(.keyDown(cKey)) == .passAddingFlags(HyperChord.flags(includeShift: true)))
    #expect(h.tapper.send(.keyUp(cKey)) == .passAddingFlags(HyperChord.flags(includeShift: true)))
    #expect(h.tapper.send(.keyUp(f19)) == .drop)
    await h.settle()
    #expect(h.poster.posted.isEmpty)
}

@Test @MainActor func tapWithBoundChordDoesNotSend() async {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock, tapAction: .tab))
    let fired = Flag(false)
    h.service.setKey(.capsLock)
    _ = try? h.service.bind(keyCode: pKey, owner: "Test") { fired.value = true }

    _ = h.tapper.send(.keyDown(f19))
    _ = h.tapper.send(.keyDown(pKey))
    _ = h.tapper.send(.keyUp(f19))
    await h.settle()
    #expect(fired.value)
    #expect(h.poster.posted.isEmpty)
}

@Test @MainActor func tapActionNoneSendsNothing() async {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock))
    h.service.setKey(.capsLock)

    _ = h.tapper.send(.keyDown(f19))
    #expect(h.tapper.send(.keyUp(f19)) == .drop)
    await h.settle()
    #expect(h.poster.posted.isEmpty)
}

@Test @MainActor func modifierDuringHoldCancelsTheTap() async {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock, tapAction: .escape))
    h.service.setKey(.capsLock)

    _ = h.tapper.send(.keyDown(f19))
    h.triggerDown.value = true
    _ = h.tapper.send(.flagsChanged)
    h.triggerDown.value = false
    _ = h.tapper.send(.keyUp(f19))
    await h.settle()
    #expect(h.poster.posted.isEmpty)
}

@Test @MainActor func changingTapActionTakesEffectWithoutRestart() async {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock))
    h.service.setKey(.capsLock)
    h.service.setTapAction(.delete)

    _ = h.tapper.send(.keyDown(f19))
    _ = h.tapper.send(.keyUp(f19))
    await h.settle()
    #expect(h.poster.posted == [51])
    #expect(HyperKeySettings.load(from: h.defaults).tapAction == .delete)
}

// MARK: Module

@MainActor
private final class NoopHotkeys: HotkeyServing {
    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        HotkeyToken(combo: combo)
    }
    func unregister(_ token: HotkeyToken) {}
}

@MainActor
private final class NoopOverlays: OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {}
    func hide(id: String) {}
}

@Test @MainActor func registryAppliesHyperOnlyWhenInstalledAndEnabled() {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock), isAllowed: false)
    // A stored installed list keeps the registry from auto-installing on a fresh start.
    h.defaults.set([String](), forKey: "funmac.installedModules")
    let registry = ModuleRegistry(
        defaults: h.defaults,
        context: AppActionContext(hotkeys: NoopHotkeys(), overlays: NoopOverlays())
    )
    registry.register(HyperKeyModule(service: h.service))
    #expect(h.hidutil.setArguments.isEmpty, "registered but not installed: nothing applied")

    registry.install("hyper")
    #expect(h.hidutil.setArguments.isEmpty, "installed but not enabled: nothing applied")

    registry.setEnabled("hyper", true)
    #expect(h.service.isActive)
    #expect(h.hidutil.lastSet?.contains(f19Entry) == true)

    registry.setEnabled("hyper", false)
    #expect(!h.service.isActive)
    #expect(h.hidutil.lastSet == HyperKeyMapping.restoreJSON(original: []))
    #expect(h.service.settings.key == .capsLock, "disabling keeps the chosen key")

    registry.setEnabled("hyper", true)
    registry.remove("hyper")
    #expect(!h.service.isActive)
    #expect(!h.service.isAllowed)
}

@Test @MainActor func registryStartsStoredInstalledAndEnabledHyperAtRegister() {
    let h = Harness(storedSettings: HyperKeySettings(key: .capsLock), isAllowed: false)
    h.defaults.set(["hyper"], forKey: "funmac.installedModules")
    h.defaults.set(["hyper"], forKey: "funmac.enabledModules")
    let registry = ModuleRegistry(
        defaults: h.defaults,
        context: AppActionContext(hotkeys: NoopHotkeys(), overlays: NoopOverlays())
    )
    registry.register(HyperKeyModule(service: h.service))

    #expect(h.service.isActive)
    #expect(h.hidutil.lastSet?.contains(f19Entry) == true)
}

@Test @MainActor func withoutInputMonitoringNothingIsAppliedAndAccessIsRequested() {
    let h = Harness()
    h.listen.value = false
    h.service.setKey(.capsLock)

    #expect(h.hidutil.setArguments.isEmpty, "keys stay normal, so Caps Lock still works")
    #expect(h.tapper.startCount == 0)
    #expect(h.service.needsInputMonitoring)
    #expect(!h.service.isActive)
    #expect(h.listenRequests.count == 1)
    #expect(h.service.settings.key == .capsLock, "the choice is kept")

    h.listen.value = true
    h.service.refreshPermission()
    #expect(h.service.isActive)
    #expect(!h.service.needsInputMonitoring)
}

@Test @MainActor func grantedInputMonitoringAppliesHyperAsBefore() {
    let h = Harness()
    h.service.setKey(.capsLock)
    #expect(h.service.isActive)
    #expect(!h.service.needsInputMonitoring)
    #expect(h.listenRequests.count == 0, "no prompt when access is already granted")
}
