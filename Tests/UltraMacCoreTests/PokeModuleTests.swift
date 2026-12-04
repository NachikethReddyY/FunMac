import Carbon
import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct PokeModuleTests {
    private let modifiers = UInt32(controlKey | optionKey)

    @Test func testToggleActionStartsThenStopsEngine() throws {
        let fixture = Fixture()
        defer { fixture.disable() }
        let toggle = try #require(fixture.module.actions.first { $0.id == "poke.toggle" })

        toggle.run(fixture.context)
        #expect(fixture.overlays.shownIDs == [PokeEngine.overlayID])
        toggle.run(fixture.context)
        #expect(fixture.overlays.hiddenIDs == [PokeEngine.overlayID])
    }

    @Test func testTogglePersistsNothingWhenDisabledModule() throws {
        let fixture = Fixture()
        fixture.disable()
        let toggle = try #require(fixture.module.actions.first { $0.id == "poke.toggle" })

        toggle.run(fixture.context)
        #expect(fixture.overlays.shownIDs.isEmpty)
        #expect(fixture.defaults.data(forKey: PokeSettings.storageKey) == nil)
    }

    @Test func testBothActionsRegisterThroughHubAtDefaultCombos() {
        let fixture = Fixture()
        defer { fixture.disable() }

        #expect(fixture.hotkeys.active.map(\.combo) == [
            KeyCombo(keyCode: 35, modifiers: modifiers),
            KeyCombo(keyCode: 17, modifiers: modifiers),
        ])

        fixture.hotkeys.press(keyCode: 35)
        #expect(fixture.overlays.shownIDs == [PokeEngine.overlayID])
    }

    @Test func testDisablingPokeReleasesBothHotkeysAndEnablingClaimsThemAgain() {
        let fixture = Fixture()
        let held = fixture.hotkeys.active
        #expect(held.count == 2)

        fixture.hub.setEnabled(ModuleCatalog.pokeID, false)
        #expect(fixture.hotkeys.active.isEmpty)
        #expect(Set(fixture.hotkeys.released) == Set(held))

        fixture.hub.setEnabled(ModuleCatalog.pokeID, true)
        #expect(fixture.hotkeys.active.map(\.combo) == held.map(\.combo))
    }

    @Test func testRebindingPresentationReRegistersAndReleasesOldCombo() throws {
        let fixture = Fixture()
        defer { fixture.disable() }
        let oldToken = try #require(fixture.hotkeys.active.first { $0.combo.keyCode == 17 })
        let newCombo = KeyCombo(keyCode: 9, modifiers: modifiers)

        fixture.hub.setShortcut(moduleID: ModuleCatalog.pokeID, actionID: "poke.presentation", combo: newCombo)

        #expect(fixture.hotkeys.released.contains(oldToken))
        #expect(fixture.hotkeys.active.map(\.combo) == [
            KeyCombo(keyCode: 35, modifiers: modifiers),
            newCombo,
        ])
        // The old combo no longer reaches Presentation Mode; the new one does.
        fixture.hotkeys.press(keyCode: 17)
        #expect(fixture.tapper.startCount == 0)
        fixture.hotkeys.press(keyCode: 9)
        #expect(fixture.tapper.startCount == 1)
        #expect(fixture.module.isPresentationActive)
    }

    @Test func testRebindingExitShortcutTurnsPresentationOffWithNewCombo() throws {
        let fixture = Fixture()
        defer { fixture.disable() }
        let newCombo = KeyCombo(keyCode: 9, modifiers: modifiers)
        fixture.hotkeys.press(keyCode: 17)
        #expect(fixture.module.isPresentationActive)

        fixture.hub.setShortcut(moduleID: ModuleCatalog.pokeID, actionID: "poke.presentation", combo: newCombo)
        fixture.hotkeys.press(keyCode: 9)

        #expect(fixture.module.isPresentationActive == false)
        #expect(fixture.overlays.hiddenIDs.contains(PokeModule.presentationBadgeID))
    }

    @Test func testHotkeyConflictDoesNotCrashAndRecordsError() {
        let fixture = Fixture(conflictingKeyCode: 35)
        defer { fixture.disable() }

        #expect(fixture.module.hotkeyError == "Could not register ⌃⌥P for Toggle Poke.")
        #expect(fixture.hotkeys.active.map(\.combo.keyCode) == [17])
    }

    @Test func testPresentationModeFailsCleanlyWithoutAccessibility() throws {
        let fixture = Fixture(trusted: false)
        defer { fixture.disable() }
        let presentation = try #require(fixture.module.actions.first { $0.id == "poke.presentation" })

        presentation.run(fixture.context)
        #expect(fixture.module.presentationError?.contains("Accessibility") == true)
        #expect(fixture.tapper.startCount == 0)
        // The badge is hidden again and an error toast is shown instead.
        #expect(fixture.overlays.hiddenIDs.contains(PokeModule.presentationBadgeID))
        #expect(fixture.overlays.shownIDs.last == "funmac.poke.presentation-error")
    }

    @Test func testPresentationDoesNotEnableWithoutExitHotkey() throws {
        let fixture = Fixture(conflictingKeyCode: 17)
        defer { fixture.disable() }
        let presentation = try #require(fixture.module.actions.first { $0.id == "poke.presentation" })

        presentation.run(fixture.context)
        #expect(fixture.tapper.startCount == 0)
        #expect(fixture.module.presentationError == "Presentation Mode exit shortcut ⌃⌥T is unavailable.")
        #expect(!fixture.overlays.shownIDs.contains(PokeModule.presentationBadgeID))
        #expect(fixture.overlays.shownIDs.last == "funmac.poke.presentation-error")
    }

    @Test func testPresentationDoesNotEnableWhenExitShortcutIsUnbound() throws {
        let fixture = Fixture()
        defer { fixture.disable() }
        let presentation = try #require(fixture.module.actions.first { $0.id == "poke.presentation" })

        fixture.hub.setShortcut(moduleID: ModuleCatalog.pokeID, actionID: "poke.presentation", combo: nil)
        presentation.run(fixture.context)

        #expect(fixture.tapper.startCount == 0)
        #expect(fixture.module.isPresentationActive == false)
        #expect(fixture.module.presentationError == "Presentation Mode has no exit shortcut. Set one for Presentation Mode to use it.")
        #expect(fixture.overlays.shownIDs.last == "funmac.poke.presentation-error")
    }

    @Test func testPresentationBadgeIsRemovedWhenTapDisables() throws {
        let fixture = Fixture()
        defer { fixture.disable() }
        let presentation = try #require(fixture.module.actions.first { $0.id == "poke.presentation" })

        presentation.run(fixture.context)
        #expect(fixture.tapper.startCount == 1)
        #expect(fixture.overlays.shownIDs == [PokeModule.presentationBadgeID, PokeEngine.overlayID])

        fixture.tapper.deliver(.tapDisabledByTimeout)
        fixture.tapper.deliver(.tapDisabledByUserInput)
        #expect(fixture.overlays.hiddenIDs == [PokeModule.presentationBadgeID])
    }

    @Test func testPresentationClicksUseLiveSoundSettings() {
        var playedSettings: [PokeSettings] = []
        let fixture = Fixture(playSound: { playedSettings.append($0) })
        defer {
            fixture.disable()
            fixture.defaults.removePersistentDomain(forName: fixture.suiteName)
        }

        fixture.module.settings.volume = 0.25
        fixture.module.settings.soundChoice = .knock
        fixture.hotkeys.press(keyCode: 17)
        let point = CGPoint(x: -100_000, y: -100_000)
        #expect(fixture.tapper.deliver(.leftMouseDown, at: point))

        fixture.module.settings.soundEnabled = false
        #expect(fixture.tapper.deliver(.rightMouseDown, at: point))
        #expect(playedSettings.count == 1)
        #expect(playedSettings.first?.volume == 0.25)
        #expect(playedSettings.first?.soundChoice == .knock)
        #expect(PokeSettings.load(from: fixture.defaults) == fixture.module.settings)

        fixture.hotkeys.press(keyCode: 17)
        #expect(fixture.overlays.hiddenIDs == [PokeModule.presentationBadgeID])
        #expect(!fixture.tapper.deliver(.leftMouseDown, at: point))
    }
}

@MainActor
private struct Fixture {
    let hotkeys: ModuleTestHotkeys
    let overlays = FakeOverlayService()
    let tapper = FakeEventTapper()
    let context: AppActionContext
    let registry: ModuleRegistry
    let hub: HubModel
    let module: PokeModule
    let suiteName = "funmac.poke.tests.\(UUID())"
    let defaults: UserDefaults

    /// Poke is installed and enabled through the registry, and the hub is built
    /// over it, so Poke's hotkeys are registered the same way the app does it.
    init(
        trusted: Bool = true,
        conflictingKeyCode: UInt32? = nil,
        playSound: @escaping @MainActor (PokeSettings) -> Void = { _ in }
    ) {
        hotkeys = ModuleTestHotkeys(conflictingKeyCode: conflictingKeyCode)
        context = AppActionContext(hotkeys: hotkeys, overlays: overlays)
        defaults = UserDefaults(suiteName: suiteName)!
        module = PokeModule(defaults: defaults, tapper: tapper, trusted: { trusted }, playSound: playSound)
        registry = ModuleRegistry(defaults: defaults, context: context)
        registry.register(module)
        registry.install(ModuleCatalog.pokeID)
        registry.setEnabled(ModuleCatalog.pokeID, true)
        hub = HubModel(registry: registry, hotkeys: hotkeys)
    }

    func disable() {
        hub.setEnabled(ModuleCatalog.pokeID, false)
    }
}

@MainActor
private final class ModuleTestHotkeys: HotkeyServing {
    let conflictingKeyCode: UInt32?
    /// Live claims, in registration order.
    private(set) var active: [HotkeyToken] = []
    private(set) var released: [HotkeyToken] = []
    private var handlers: [UInt32: () -> Void] = [:]

    init(conflictingKeyCode: UInt32?) {
        self.conflictingKeyCode = conflictingKeyCode
    }

    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        if combo.keyCode == conflictingKeyCode {
            throw HotkeyError.conflict(owner: "Another module")
        }
        let token = HotkeyToken(combo: combo)
        active.append(token)
        handlers[combo.keyCode] = handler
        return token
    }

    func unregister(_ token: HotkeyToken) {
        released.append(token)
        active.removeAll { $0 == token }
        handlers.removeValue(forKey: token.combo.keyCode)
    }

    func press(keyCode: UInt32) {
        handlers[keyCode]?()
    }
}
