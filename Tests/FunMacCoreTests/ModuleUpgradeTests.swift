import Foundation
import Testing
@testable import FunMacCore

@MainActor
struct ModuleUpgradeTests {
    private func defaults() -> UserDefaults {
        let name = "ModuleUpgradeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func testExistingInstallGetsNewDefaultOnFeatures() {
        let defaults = defaults()
        // An install from before clipboard and screenshots existed.
        defaults.set(["poke", "hyper"], forKey: "funmac.installedModules")
        defaults.set(["poke"], forKey: "funmac.enabledModules")

        let registry = ModuleRegistry(defaults: defaults)

        #expect(registry.isInstalled("clipboard"))
        #expect(registry.isEnabled("clipboard"))
        #expect(registry.isInstalled("screenshot"))
        #expect(registry.isEnabled("screenshot"))
        #expect(registry.isEnabled("poke"), "existing choices are kept")
        #expect(!registry.isEnabled("hyper"), "existing choices are kept")
    }

    @Test func testRemovedFeatureStaysRemovedAfterUpgrade() {
        let defaults = defaults()
        defaults.set(["poke"], forKey: "funmac.installedModules")
        defaults.set(["poke", "clipboard", "screenshot"], forKey: "funmac.knownCatalogIDs")

        let registry = ModuleRegistry(defaults: defaults)

        #expect(!registry.isInstalled("clipboard"), "a feature the user removed is not reinstalled")
        #expect(!registry.isInstalled("screenshot"))
    }

    @Test func testUpgradeRunsOnlyOncePerNewFeature() {
        let defaults = defaults()
        defaults.set(["poke", "hyper"], forKey: "funmac.installedModules")
        _ = ModuleRegistry(defaults: defaults)
        // The user turns the screenshot feature off, then launches again.
        ModuleRegistry(defaults: defaults).remove("screenshot")

        let again = ModuleRegistry(defaults: defaults)
        #expect(!again.isInstalled("screenshot"))
    }
}
