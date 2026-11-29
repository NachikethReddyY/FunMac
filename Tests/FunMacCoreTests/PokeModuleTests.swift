import Carbon
import Foundation
import Testing
@testable import FunMacCore

@MainActor
struct PokeModuleTests {
    @Test func testToggleActionStartsThenStopsEngine() throws {
        let fixture = Fixture()
        defer { fixture.module.stop() }
        let toggle = try #require(fixture.module.actions.first { $0.id == "poke.toggle" })

        toggle.run(fixture.context)
        #expect(fixture.overlays.shownIDs == [PokeEngine.overlayID])
        toggle.run(fixture.context)
        #expect(fixture.overlays.hiddenIDs == [PokeEngine.overlayID])
    }

    @Test func testTogglePersistsNothingWhenDisabledModule() throws {
        let fixture = Fixture()
        fixture.module.stop()
        let toggle = try #require(fixture.module.actions.first { $0.id == "poke.toggle" })

        toggle.run(fixture.context)
        #expect(fixture.overlays.shownIDs.isEmpty)
        #expect(fixture.defaults.data(forKey: PokeSettings.storageKey) == nil)
    }

    @Test func testRegistersToggleHotkeyOnStartAndReleasesOnStop() {
        let fixture = Fixture()
        let modifiers = UInt32(controlKey | optionKey)
        let shortcuts = [
            KeyCombo(keyCode: 35, modifiers: modifiers),
            KeyCombo(keyCode: 17, modifiers: modifiers),
        ]
        #expect(fixture.hotkeys.tokens.map(\.combo) == shortcuts)

        fixture.hotkeys.press(keyCode: 35)
        #expect(fixture.overlays.shownIDs == [PokeEngine.overlayID])
        fixture.module.stop()
        #expect(fixture.hotkeys.released == fixture.hotkeys.tokens)
        #expect(fixture.overlays.hiddenIDs == [PokeEngine.overlayID])
    }

    @Test func testHotkeyConflictDoesNotCrashAndRecordsError() {
        let fixture = Fixture(conflictingKeyCode: 35)
        defer { fixture.module.stop() }

        #expect(fixture.module.hotkeyError?.contains("⌃⌥P") == true)
        #expect(fixture.hotkeys.tokens.map(\.combo.keyCode) == [17])
    }

    @Test func testPresentationModeFailsCleanlyWithoutAccessibility() throws {
        let fixture = Fixture(trusted: false)
        defer { fixture.module.stop() }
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
        defer { fixture.module.stop() }
        let presentation = try #require(fixture.module.actions.first { $0.id == "poke.presentation" })

        presentation.run(fixture.context)
        #expect(fixture.tapper.startCount == 0)
        #expect(!fixture.overlays.shownIDs.contains(PokeModule.presentationBadgeID))
        #expect(fixture.overlays.shownIDs.last == "funmac.poke.presentation-error")
    }

    @Test func testPresentationBadgeIsRemovedWhenTapDisables() throws {
        let fixture = Fixture()
        defer { fixture.module.stop() }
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
            fixture.module.stop()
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
    let module: PokeModule
    let suiteName = "funmac.poke.tests.\(UUID())"
    let defaults: UserDefaults

    init(
        trusted: Bool = true,
        conflictingKeyCode: UInt32? = nil,
        playSound: @escaping @MainActor (PokeSettings) -> Void = { _ in }
    ) {
        hotkeys = ModuleTestHotkeys(conflictingKeyCode: conflictingKeyCode)
        context = AppActionContext(hotkeys: hotkeys, overlays: overlays)
        defaults = UserDefaults(suiteName: suiteName)!
        module = PokeModule(defaults: defaults, tapper: tapper, trusted: { trusted }, playSound: playSound)
        module.start(context: context)
    }
}

@MainActor
private final class ModuleTestHotkeys: HotkeyServing {
    let conflictingKeyCode: UInt32?
    private(set) var tokens: [HotkeyToken] = []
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
        tokens.append(token)
        handlers[combo.keyCode] = handler
        return token
    }

    func unregister(_ token: HotkeyToken) {
        released.append(token)
        handlers.removeValue(forKey: token.combo.keyCode)
    }

    func press(keyCode: UInt32) {
        handlers[keyCode]?()
    }
}
