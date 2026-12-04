import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import UltraMacCore

@MainActor
private final class FakeModule: FunModule {
    let id: String
    var name: String
    var symbol: String
    var actions: [FunAction]
    var starts = 0
    var stops = 0

    init(id: String, name: String? = nil, symbol: String = "star", actions: [FunAction] = []) {
        self.id = id
        self.name = name ?? id
        self.symbol = symbol
        self.actions = actions
    }

    func start(context: ActionContext) { starts += 1 }
    func stop() { stops += 1 }
}

@MainActor
private final class FakeHotkeys: HotkeyServing {
    struct Registration {
        let combo: KeyCombo
        let owner: String
        let handler: () -> Void
    }

    /// Active registrations, keyed by token.
    private(set) var registrations: [HotkeyToken: Registration] = [:]
    /// Every `register` call, in order.
    private(set) var registerCalls: [(combo: KeyCombo, owner: String)] = []
    /// Every `unregister` call, in order.
    private(set) var unregisterCalls: [HotkeyToken] = []
    /// Combos for which `register` throws `HotkeyError.conflict`.
    var conflictCombos: Set<KeyCombo> = []
    /// Owner name reported in `HotkeyError.conflict`.
    var conflictOwner = "Someone Else"

    var activeCombos: [KeyCombo] { registrations.values.map(\.combo) }

    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        registerCalls.append((combo, owner))
        if conflictCombos.contains(combo) { throw HotkeyError.conflict(owner: conflictOwner) }
        let token = HotkeyToken(combo: combo)
        registrations[token] = Registration(combo: combo, owner: owner, handler: handler)
        return token
    }

    func unregister(_ token: HotkeyToken) {
        unregisterCalls.append(token)
        registrations[token] = nil
    }

    func activeTokens(combo: KeyCombo) -> [HotkeyToken] {
        registrations.filter { $0.value.combo == combo }.map(\.key)
    }
}

@MainActor
private final class FakeOverlays: OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {}
    func hide(id: String) {}
}

// Reuses `FakeEventTapper` from PresentationModeTests.swift.

@MainActor
struct HubModelTests {
    private let comboA = KeyCombo(keyCode: 0, modifiers: 0x100)   // ⌘A-ish
    private let comboB = KeyCombo(keyCode: 1, modifiers: 0x100)
    private let comboC = KeyCombo(keyCode: 2, modifiers: 0x100)

    // MARK: Helpers

    private func makeDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        // Clean slate: no migration, nothing installed or enabled.
        defaults.set([String](), forKey: "funmac.installedModules")
        defaults.set([String](), forKey: "funmac.enabledModules")
        return defaults
    }

    private func makeRegistry(defaults: UserDefaults, contextHotkeys: HotkeyServing? = nil) -> ModuleRegistry {
        ModuleRegistry(
            defaults: defaults,
            context: AppActionContext(hotkeys: contextHotkeys ?? FakeHotkeys(), overlays: FakeOverlays())
        )
    }

    private func action(
        id: String = "a",
        title: String = "Action",
        symbol: String = "bolt",
        defaultShortcut: KeyCombo? = nil,
        runsWhenDisabled: Bool = false,
        onRun: @escaping @MainActor () -> Void = {}
    ) -> FunAction {
        FunAction(
            id: id, title: title, symbol: symbol, defaultShortcut: defaultShortcut,
            runsWhenDisabled: runsWhenDisabled
        ) { _ in onRun() }
    }

    /// Registry + hub over one fake hotkey service; `modules` registered,
    /// installed, and enabled before the hub is built.
    private func makeHub(
        modules: [FakeModule],
        shortcutStore: ShortcutStore = ShortcutStore(),
        enabled: Bool = true
    ) -> (hub: HubModel, hotkeys: FakeHotkeys, registry: ModuleRegistry, defaults: UserDefaults) {
        let defaults = makeDefaults()
        let registry = makeRegistry(defaults: defaults)
        let hotkeys = FakeHotkeys()
        for module in modules {
            registry.register(module)
            registry.install(module.id)
            if enabled { registry.setEnabled(module.id, true) }
        }
        let hub = HubModel(registry: registry, shortcutStore: shortcutStore, hotkeys: hotkeys)
        return (hub, hotkeys, registry, defaults)
    }

    private func installedRow(_ hub: HubModel, _ id: String) -> HubModel.InstalledRow? {
        hub.installedRows.first { $0.id == id }
    }

    private func actionRow(_ hub: HubModel, _ moduleID: String, _ actionID: String) -> HubModel.ActionRow? {
        installedRow(hub, moduleID)?.actions.first { $0.id == actionID }
    }

    // MARK: Library rows

    @Test func testLibraryRowsReflectInstallState() {
        let defaults = makeDefaults()
        let registry = makeRegistry(defaults: defaults)
        let hub = HubModel(registry: registry, hotkeys: FakeHotkeys())

        let ids = hub.libraryRows.map(\.id)
        #expect(ids == ModuleCatalog.all.map(\.id))
        #expect(!ids.contains("hello"))
        #expect(hub.libraryRows.contains { $0.id == ModuleCatalog.pokeID && !$0.isInstalled })
        #expect(hub.libraryRows.contains { $0.id == ModuleCatalog.hyperID && !$0.isInstalled })

        let hyper = hub.libraryRows.first { $0.id == ModuleCatalog.hyperID }
        #expect(hyper?.name == "Hyper Key")
        #expect(hyper?.symbol == "keyboard")
        #expect(hyper?.summary == "Turn one key into ⌃⌥⇧⌘ for shortcuts")

        hub.install(id: ModuleCatalog.hyperID)
        #expect(hub.libraryRows.first { $0.id == ModuleCatalog.hyperID }?.isInstalled == true)
    }

    // MARK: install / remove

    @Test func testInstallAndRemoveUpdateRows() {
        let (hub, _, _, _) = makeHub(modules: [FakeModule(id: "m1")], enabled: false)

        // makeHub installs; remove first to test installing fresh.
        hub.remove(id: "m1")
        #expect(installedRow(hub, "m1") == nil)

        hub.install(id: "m1")
        let row = installedRow(hub, "m1")
        #expect(row != nil)
        #expect(row?.isEnabled == false) // installing does not start it
        #expect(row?.name == "m1")
    }

    @Test func testSetEnabledUpdatesRow() {
        let (hub, _, _, _) = makeHub(modules: [FakeModule(id: "m1")], enabled: false)
        #expect(installedRow(hub, "m1")?.isEnabled == false)

        hub.setEnabled("m1", true)
        #expect(installedRow(hub, "m1")?.isEnabled == true)

        hub.setEnabled("m1", false)
        #expect(installedRow(hub, "m1")?.isEnabled == false)
    }

    @Test func testRemoveUnregistersModuleHotkeys() {
        let module = FakeModule(id: "m1", actions: [
            action(id: "a", defaultShortcut: comboA),
            action(id: "b", defaultShortcut: comboB),
        ])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])

        let ownedTokens = hotkeys.registrations.filter { $0.value.owner == "m1" }.map(\.key)
        #expect(ownedTokens.count == 2)

        hub.remove(id: "m1")

        #expect(hotkeys.registrations.isEmpty)
        for token in ownedTokens {
            #expect(hotkeys.unregisterCalls.contains(token))
        }
        #expect(installedRow(hub, "m1") == nil)
    }

    @Test func testDisableReleasesEveryTokenModuleOwns() {
        let module = FakeModule(id: "m1", actions: [
            action(id: "a", defaultShortcut: comboA),
            action(id: "b", defaultShortcut: comboB),
        ])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])
        #expect(hotkeys.registrations.count == 2)

        hub.setEnabled("m1", false)

        #expect(hotkeys.registrations.isEmpty)
        #expect(hotkeys.unregisterCalls.count == 2)
        // Actions still listed; nothing bound.
        #expect(actionRow(hub, "m1", "a")?.isBound == false)
        #expect(actionRow(hub, "m1", "a")?.effectiveShortcut == comboA)
    }

    // MARK: actions

    @Test func testActionsAreExposedWithEffectiveShortcut() {
        let module = FakeModule(id: "m1", actions: [action(id: "a", title: "Do", symbol: "bolt", defaultShortcut: comboA)])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])

        let row = actionRow(hub, "m1", "a")
        #expect(row?.title == "Do")
        #expect(row?.symbol == "bolt")
        #expect(row?.effectiveShortcut == comboA)
        #expect(row?.isBound == true)
        #expect(row?.conflictOwner == nil)
        #expect(hotkeys.activeCombos == [comboA])
        #expect(hotkeys.registerCalls.first?.owner == "m1")
    }

    @Test func testRunRunsActionWithModuleContext() {
        var runs = 0
        let module = FakeModule(id: "m1", actions: [action(id: "a", onRun: { runs += 1 })])
        let (hub, _, _, _) = makeHub(modules: [module])

        hub.run(actionID: "a", in: "m1")
        #expect(runs == 1)

        // Unknown action / module are no-ops.
        hub.run(actionID: "nope", in: "m1")
        hub.run(actionID: "a", in: "nope")
        #expect(runs == 1)
    }

    @Test func testRunRequiresEnabledUnlessRunsWhenDisabled() {
        var runsWhenDisabled = 0
        var needsEnabled = 0
        let module = FakeModule(id: "m1", actions: [
            action(id: "always", runsWhenDisabled: true, onRun: { runsWhenDisabled += 1 }),
            action(id: "gated", onRun: { needsEnabled += 1 }),
        ])
        let (hub, _, _, _) = makeHub(modules: [module], enabled: false)

        hub.run(actionID: "always", in: "m1")
        hub.run(actionID: "gated", in: "m1")
        #expect(runsWhenDisabled == 1)
        #expect(needsEnabled == 0)
    }

    @Test func testHotkeyFireRunsAction() throws {
        var runs = 0
        let module = FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: comboA, onRun: { runs += 1 })])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])
        _ = hub

        let registration = try #require(hotkeys.registrations.values.first)
        registration.handler()
        #expect(runs == 1)
    }

    // MARK: shortcut changes

    @Test func testShortcutChangeReRegistersAndUnregistersOld() {
        let module = FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: comboA)])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])

        let oldToken = hotkeys.activeTokens(combo: comboA).first
        #expect(oldToken != nil)

        hub.setShortcut(moduleID: "m1", actionID: "a", combo: comboB)

        // Old token released, new combo claimed.
        #expect(oldToken.map { hotkeys.unregisterCalls.contains($0) } == true)
        #expect(hotkeys.activeCombos == [comboB])
        #expect(hotkeys.registerCalls.last?.combo == comboB)
        let row = actionRow(hub, "m1", "a")
        #expect(row?.effectiveShortcut == comboB)
        #expect(row?.isBound == true)
        #expect(row?.conflictOwner == nil)
    }

    @Test func testUnbindingShortcutReleasesRegistration() {
        let module = FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: comboA)])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])
        #expect(hotkeys.registrations.count == 1)

        hub.setShortcut(moduleID: "m1", actionID: "a", combo: nil)

        #expect(hotkeys.registrations.isEmpty)
        let row = actionRow(hub, "m1", "a")
        #expect(row?.effectiveShortcut == nil)
        #expect(row?.isBound == false)
    }

    @Test func testUnboundActionHasNoRegistration() {
        let module = FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: nil)])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])

        #expect(hotkeys.registerCalls.isEmpty)
        #expect(hotkeys.registrations.isEmpty)
        let row = actionRow(hub, "m1", "a")
        #expect(row?.effectiveShortcut == nil)
        #expect(row?.isBound == false)
    }

    @Test func testConflictKeepsOldRegistrationAndReportsOwner() {
        let module = FakeModule(id: "m1", name: "My Module", actions: [action(id: "a", defaultShortcut: comboA)])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])

        let oldToken = hotkeys.activeTokens(combo: comboA).first
        #expect(oldToken != nil)
        hotkeys.conflictCombos = [comboC]
        hotkeys.conflictOwner = "Other Owner"

        hub.setShortcut(moduleID: "m1", actionID: "a", combo: comboC)

        // Old registration stays in place; nothing claimed for the new combo.
        #expect(hotkeys.activeCombos == [comboA])
        #expect(oldToken.map { hotkeys.registrations[$0] != nil } == true)
        #expect(oldToken.map { hotkeys.unregisterCalls.contains($0) } == false)
        #expect(hotkeys.activeTokens(combo: comboC).isEmpty)
        // Conflict reported, previous shortcut intact.
        let row = actionRow(hub, "m1", "a")
        #expect(row?.conflictOwner == "Other Owner")
        #expect(row?.effectiveShortcut == comboA)
        #expect(row?.isBound == true)
    }

    @Test func testResetShortcutReturnsToDefault() {
        let module = FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: comboA)])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])

        hub.setShortcut(moduleID: "m1", actionID: "a", combo: comboB)
        #expect(hotkeys.activeCombos == [comboB])
        #expect(actionRow(hub, "m1", "a")?.effectiveShortcut == comboB)

        hub.resetShortcut(moduleID: "m1", actionID: "a")

        #expect(hotkeys.activeCombos == [comboA])
        let row = actionRow(hub, "m1", "a")
        #expect(row?.effectiveShortcut == comboA)
        #expect(row?.isBound == true)
        #expect(row?.conflictOwner == nil)
    }

    @Test func testResetUnboundActionReturnsToDefault() {
        let module = FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: comboA)])
        let (hub, hotkeys, _, _) = makeHub(modules: [module])

        hub.setShortcut(moduleID: "m1", actionID: "a", combo: nil)
        #expect(hotkeys.registrations.isEmpty)

        hub.resetShortcut(moduleID: "m1", actionID: "a")
        #expect(hotkeys.activeCombos == [comboA])
        #expect(actionRow(hub, "m1", "a")?.effectiveShortcut == comboA)
    }

    @Test func testShortcutOverridesPersistInShortcutStore() {
        let module = FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: comboA)])
        let defaults = makeDefaults()
        let registry = makeRegistry(defaults: defaults)
        registry.register(module)
        registry.install("m1")
        registry.setEnabled("m1", true)
        let shortcutDefaults = UserDefaults(suiteName: UUID().uuidString)!
        let hub = HubModel(registry: registry, shortcutDefaults: shortcutDefaults, hotkeys: FakeHotkeys())

        hub.setShortcut(moduleID: "m1", actionID: "a", combo: comboB)

        let reloaded = ShortcutStore(defaults: shortcutDefaults)
        #expect(reloaded.effectiveShortcut(actionID: "a", default: comboA) == comboB)
    }

    // MARK: Poke exposure

    @Test func testPokeActionsExposedWithDefaultShortcuts() throws {
        let defaults = makeDefaults()
        let registry = makeRegistry(defaults: defaults)
        let poke = PokeModule(defaults: defaults, tapper: FakeEventTapper(), trusted: { false }, playSound: { _ in })
        registry.register(poke)
        registry.install(ModuleCatalog.pokeID)
        // Not enabling Poke: no hotkeys registered; actions still listed.
        let hub = HubModel(registry: registry, hotkeys: FakeHotkeys())

        let row = try #require(installedRow(hub, ModuleCatalog.pokeID))
        #expect(row.actions.map(\.id) == ["poke.toggle", "poke.presentation"])
        let toggle = try #require(row.actions.first { $0.id == "poke.toggle" })
        #expect(toggle.effectiveShortcut == KeyCombo(keyCode: 35, modifiers: UInt32(0x1000 | 0x0800))) // ⌃⌥P
        let presentation = try #require(row.actions.first { $0.id == "poke.presentation" })
        #expect(presentation.effectiveShortcut == KeyCombo(keyCode: 17, modifiers: UInt32(0x1000 | 0x0800))) // ⌃⌥T
    }

    // MARK: Shortcut query (used by Poke's Presentation Mode)

    @Test func testShortcutQueryReportsEffectiveShortcutAndBinding() {
        let module = FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: comboA)])
        let (hub, _, registry, _) = makeHub(modules: [module])

        #expect(hub.actionShortcut(moduleID: "m1", actionID: "a") == ActionShortcut(combo: comboA, isBound: true))
        #expect(registry.actionContext.shortcuts.shortcut(moduleID: "m1", actionID: "a")
            == ActionShortcut(combo: comboA, isBound: true))

        hub.setShortcut(moduleID: "m1", actionID: "a", combo: nil)
        #expect(hub.actionShortcut(moduleID: "m1", actionID: "a") == ActionShortcut(combo: nil, isBound: false))

        hub.setShortcut(moduleID: "m1", actionID: "a", combo: comboB)
        #expect(registry.actionContext.shortcuts.shortcut(moduleID: "m1", actionID: "a")
            == ActionShortcut(combo: comboB, isBound: true))
        #expect(hub.actionShortcut(moduleID: "m1", actionID: "missing") == nil)
    }

    @Test func testShortcutQueryIsNilBeforeAnyHubExists() {
        let registry = makeRegistry(defaults: makeDefaults())
        #expect(registry.actionContext.shortcuts.shortcut(moduleID: "m1", actionID: "a") == nil)
    }

    @Test func testPokeHotkeysAreRegisteredByHubWhenEnabled() {
        let defaults = makeDefaults()
        let hotkeys = FakeHotkeys()
        let registry = makeRegistry(defaults: defaults, contextHotkeys: hotkeys)
        let poke = PokeModule(defaults: defaults, tapper: FakeEventTapper(), trusted: { false }, playSound: { _ in })
        registry.register(poke)
        registry.install(ModuleCatalog.pokeID)
        let hub = HubModel(registry: registry, hotkeys: hotkeys)
        #expect(hotkeys.registerCalls.isEmpty)

        hub.setEnabled(ModuleCatalog.pokeID, true)

        // The hub registers both Poke actions at their default combos.
        #expect(hotkeys.registerCalls.map(\.owner) == ["Poke", "Poke"])
        #expect(Set(hotkeys.registerCalls.map(\.combo)) == [
            KeyCombo(keyCode: 35, modifiers: 0x1000 | 0x0800),
            KeyCombo(keyCode: 17, modifiers: 0x1000 | 0x0800),
        ])
        let toggle = actionRow(hub, ModuleCatalog.pokeID, "poke.toggle")
        #expect(toggle?.conflictOwner == nil)
        #expect(toggle?.isBound == true)
    }

    // MARK: Runnable and data

    @Test func testIsRunnableFollowsEnableAndRunsWhenDisabled() {
        let module = FakeModule(id: "m1", actions: [
            action(id: "always", runsWhenDisabled: true),
            action(id: "gated"),
        ])
        let (hub, _, _, _) = makeHub(modules: [module], enabled: false)
        #expect(actionRow(hub, "m1", "always")?.isRunnable == true)
        #expect(actionRow(hub, "m1", "gated")?.isRunnable == false)

        hub.setEnabled("m1", true)
        #expect(actionRow(hub, "m1", "gated")?.isRunnable == true)
    }

    @Test func testDeleteDataRemovesModuleKeysAndOverridesOnly() {
        let defaults = makeDefaults()
        let hotkeys = FakeHotkeys()
        let registry = makeRegistry(defaults: defaults)
        registry.register(FakeModule(id: "m1", actions: [action(id: "a", defaultShortcut: comboA)]))
        registry.install("m1")
        registry.setEnabled("m1", true)
        defaults.set("kept", forKey: "other.key")
        defaults.set(true, forKey: "funmac.m1.option")
        defaults.set(true, forKey: "funmac.m10.option") // a different module id must survive
        let shortcutDefaults = UserDefaults(suiteName: UUID().uuidString)!
        let hub = HubModel(registry: registry, shortcutDefaults: shortcutDefaults, hotkeys: hotkeys)
        hub.setShortcut(moduleID: "m1", actionID: "a", combo: comboB)
        #expect(!ShortcutStore(defaults: shortcutDefaults).overrides.isEmpty)

        hub.deleteData(id: "m1")

        #expect(defaults.object(forKey: "funmac.m1.option") == nil)
        #expect(defaults.bool(forKey: "funmac.m10.option"))
        #expect(defaults.string(forKey: "other.key") == "kept")
        #expect(!registry.isInstalled("m1"))
        #expect(hotkeys.registrations.isEmpty)
        #expect(ShortcutStore(defaults: shortcutDefaults).overrides.isEmpty)
    }

    @Test func testSettingsViewIsNilForModuleWithoutOne() {
        let (hub, _, _, _) = makeHub(modules: [FakeModule(id: "m1")])
        #expect(hub.settingsView(moduleID: "m1") == nil)
        #expect(hub.settingsView(moduleID: "missing") == nil)
    }
}
