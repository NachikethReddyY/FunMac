import Foundation
import SwiftUI
import Testing
@testable import UltraMacCore

@MainActor
private final class FakeModule: FunModule {
    let id: String
    var name: String { id }
    var symbol: String { "sparkles" }
    var actions: [FunAction] = []
    var starts = 0
    var stops = 0
    init(id: String) { self.id = id }
    func start(context: ActionContext) { starts += 1 }
    func stop() { stops += 1 }
}

@MainActor
private final class FakeHotkeys: HotkeyServing {
    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        HotkeyToken(combo: combo)
    }
    func unregister(_ token: HotkeyToken) {}
}

@MainActor private final class FakeOverlays: OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {}
    func hide(id: String) {}
}

@MainActor
struct ModuleRegistryInstallTests {
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: UUID().uuidString)!
    }

    private func makeRegistry(defaults: UserDefaults) -> ModuleRegistry {
        ModuleRegistry(defaults: defaults, context: AppActionContext(hotkeys: FakeHotkeys(), overlays: FakeOverlays()))
    }

    // MARK: install / remove

    @Test func testInstallDoesNotStart() {
        let registry = makeRegistry(defaults: makeDefaults())
        let module = FakeModule(id: "test")
        registry.register(module)
        registry.remove("test")

        registry.install("test")

        #expect(registry.isInstalled("test"))
        #expect(!registry.isEnabled("test"))
        #expect(module.starts == 0)
    }

    @Test func testRemoveStopsAndClearsEnabledState() {
        let defaults = makeDefaults()
        let registry = makeRegistry(defaults: defaults)
        let module = FakeModule(id: "test")
        registry.register(module)
        registry.setEnabled("test", true)
        #expect(module.starts == 1)

        registry.remove("test")

        #expect(module.stops == 1)
        #expect(!registry.isInstalled("test"))
        #expect(!registry.isEnabled("test"))
        // Persisted state is cleared for a later re-install.
        #expect(defaults.stringArray(forKey: "funmac.installedModules")?.contains("test") == false)
        #expect(defaults.stringArray(forKey: "funmac.enabledModules")?.contains("test") == false)
    }

    @Test func testRemoveKeepsModuleOwnSettingsKeys() {
        let defaults = makeDefaults()
        let registry = makeRegistry(defaults: defaults)
        let module = FakeModule(id: "test")
        registry.register(module)
        registry.setEnabled("test", true)
        defaults.set("custom", forKey: "funmac.test.ownSetting")

        registry.remove("test")

        #expect(defaults.string(forKey: "funmac.test.ownSetting") == "custom")
    }

    @Test func testReinstallRestoresSettings() {
        let defaults = makeDefaults()
        let registry = makeRegistry(defaults: defaults)
        registry.register(FakeModule(id: "test"))
        defaults.set(["a", "b"], forKey: "funmac.test.list")

        registry.remove("test")
        registry.install("test")

        #expect(registry.isInstalled("test"))
        #expect(defaults.stringArray(forKey: "funmac.test.list") == ["a", "b"])
    }

    @Test func testEnableWithoutInstallIsNoOp() {
        let registry = makeRegistry(defaults: makeDefaults())
        let module = FakeModule(id: "test")
        registry.register(module)

        registry.remove("test")
        registry.setEnabled("test", true)

        #expect(!registry.isEnabled("test"))
        #expect(module.starts == 0)
    }

    @Test func testEnableUnknownIDIsNoOp() {
        let registry = makeRegistry(defaults: makeDefaults())
        registry.setEnabled("ghost", true)
        #expect(!registry.isEnabled("ghost"))
    }

    @Test func testDisableOnRemovedModuleIsNoOp() {
        let registry = makeRegistry(defaults: makeDefaults())
        let module = FakeModule(id: "test")
        registry.register(module)
        registry.setEnabled("test", true)
        registry.remove("test")
        let stopsAfterRemove = module.stops

        registry.setEnabled("test", false)

        #expect(module.stops == stopsAfterRemove)
        #expect(!registry.isEnabled("test"))
    }

    // MARK: migration

    @Test func testMigrationInstallsEnabledPlusCatalogDefaultsWhenKeyAbsent() {
        let defaults = makeDefaults()
        defaults.set(["foo"], forKey: "funmac.enabledModules")
        #expect(defaults.stringArray(forKey: "funmac.installedModules") == nil)

        let registry = makeRegistry(defaults: defaults)

        let installed = registry.installedIDs
        #expect(installed.contains("foo"))                                   // currently enabled
        #expect(installed.contains(ModuleCatalog.pokeID))                    // catalog enabledByDefault
        #expect(defaults.stringArray(forKey: "funmac.installedModules") != nil) // persisted
    }

    @Test func testMigrationSkippedWhenKeyPresent() {
        let defaults = makeDefaults()
        defaults.set(["foo"], forKey: "funmac.enabledModules")
        defaults.set(["only"], forKey: "funmac.installedModules")

        let registry = makeRegistry(defaults: defaults)

        // The saved entry is kept. Upgrading may add features introduced since
        // the last run, and nothing else.
        #expect(registry.installedIDs.contains("only"))
        #expect(Set(registry.installedIDs).isSubset(of: ["only", "clipboard", "screenshot", "optimiser"]))
        #expect(!registry.isInstalled("foo"))
        #expect(!registry.isInstalled(ModuleCatalog.pokeID))
    }

    @Test func testFreshInstallMigrationInstallsCatalogDefaults() {
        let registry = makeRegistry(defaults: makeDefaults())
        #expect(registry.isInstalled(ModuleCatalog.pokeID))
    }

    @Test func testStoredIDNotInCatalogIsIgnored() {
        // "hello" was a removed feature. Its stored IDs must not count as installed or enabled.
        let defaults = makeDefaults()
        defaults.set(["hello"], forKey: "funmac.installedModules")
        defaults.set(["hello"], forKey: "funmac.enabledModules")
        let registry = makeRegistry(defaults: defaults)

        #expect(!registry.isInstalled("hello"))
        #expect(!registry.isEnabled("hello"))
        registry.setEnabled("hello", true)
        #expect(!registry.isEnabled("hello"))
    }
}
