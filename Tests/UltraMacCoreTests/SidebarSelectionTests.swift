import Testing
@testable import UltraMacCore

struct SidebarSelectionTests {
    @Test func testMissingSelectionShowsFeatures() {
        #expect(SidebarItem.resolved(nil, installedIDs: []) == .features)
        #expect(SidebarItem.resolved(nil, installedIDs: ["poke"]) == .features)
    }

    @Test func testInstalledModuleKeepsItsSelection() {
        #expect(SidebarItem.resolved(.module("poke"), installedIDs: ["poke"]) == .module("poke"))
    }

    @Test func testRemovedModuleFallsBackToFeatures() {
        #expect(SidebarItem.resolved(.module("poke"), installedIDs: []) == .features)
        #expect(SidebarItem.resolved(.module("poke"), installedIDs: ["hello"]) == .features)
    }

    @Test func testFixedPagesAreKeptWhateverIsInstalled() {
        // Hyper Key has no page of its own any more: it lives on its feature page.
        for item in [SidebarItem.features, .settings] {
            #expect(SidebarItem.resolved(item, installedIDs: []) == item)
            #expect(SidebarItem.resolved(item, installedIDs: ["poke"]) == item)
        }
    }
}
