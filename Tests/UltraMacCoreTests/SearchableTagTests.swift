import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct SearchableTagTests {
    @Test func testDescriptionIsSearchableOnTheFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("searchable-\(UUID().uuidString).png")
        try Data([1, 2, 3]).write(to: url)
        try ScreenshotOutput.tagSearchable(url, description: "Quarterly Budget Review\nNet income 33,300")
        #expect(ScreenshotOutput.searchableDescription(url) == "Quarterly Budget Review\nNet income 33,300")
    }

    @Test func testUntaggedFileHasNoDescription() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("plain-\(UUID().uuidString).png")
        try Data([1]).write(to: url)
        #expect(ScreenshotOutput.searchableDescription(url) == nil)
    }

    @Test func testAINamingIsOnByDefault() {
        let name = "searchable-defaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        #expect(ScreenshotSettings.aiNamingEnabled(defaults: defaults))
    }
}
