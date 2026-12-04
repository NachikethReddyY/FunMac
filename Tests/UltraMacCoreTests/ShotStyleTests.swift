import Foundation
import Testing
@testable import UltraMacCore

struct ShotStyleTests {
    private func roundTrip<T: Codable & Equatable>(_ value: T) throws {
        let decoded = try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
        #expect(decoded == value)
    }

    private func defaults() throws -> (UserDefaults, String) {
        let suite = "ShotStyleTests.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    @Test func everyEnumCaseRoundTrips() throws {
        let backdrops: [Backdrop] = [.none, .solid(.white), .gradient([.white, .black], angleDegrees: 45), .wallpaper, .blurred]
        for backdrop in backdrops { try roundTrip(backdrop) }
        for frame in ShotFrame.allCases { try roundTrip(frame) }
        for layout in MultiLayout.allCases { try roundTrip(layout) }
        for preset in CanvasSize.presets { try roundTrip(preset.size) }
        for format in ExportOptions.Format.allCases { try roundTrip(format) }
        for size: ExportOptions.Size in [.original, .width(800), .longEdge(900), .scale(0.5)] {
            try roundTrip(ExportOptions(format: .jpeg, jpegQuality: 0.7, size: size))
        }
    }

    @Test func builtInsDecodeAndKeepTheirIDs() throws {
        #expect(ShotStyle.builtIns.map(\.name) == ["Clean", "Plain White", "Dark Window", "Phone Mockup"])
        #expect(Set(ShotStyle.builtIns.map(\.id)).count == 4)
        try roundTrip(ShotStyle.builtIns)
    }

    @MainActor @Test func storeAddsRenamesAndRemoves() throws {
        let (defaults, suite) = try defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = StyleStore(defaults: defaults)
        #expect(store.styles == ShotStyle.builtIns)

        let added = store.add(ShotStyle(name: "Mine"))
        let copy = store.add(added)
        #expect(copy.id != added.id)
        #expect(copy.name == "Mine 2")
        store.rename(added.id, to: "Work")
        store.rename(added.id, to: "  ")
        #expect(store.style(named: "wORK")?.id == added.id)
        var changed = try #require(store.style(named: "Work"))
        changed.shadow = 0
        store.update(changed)
        #expect(StyleStore(defaults: defaults).style(named: "Work")?.shadow == 0)

        store.remove(copy.id)
        #expect(StyleStore.load(defaults: defaults).count == ShotStyle.builtIns.count + 1)
    }

    @MainActor @Test func removingTheAutoStyleTurnsAutoApplyOff() throws {
        let (defaults, suite) = try defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = StyleStore(defaults: defaults)
        let id = ShotStyle.builtIns[1].id
        store.setAutoStyle(id)
        #expect(StyleStore(defaults: defaults).autoStyle?.id == id)
        store.remove(id)
        #expect(store.autoStyle == nil)
        #expect(defaults.string(forKey: StyleStore.autoStyleKey) == nil)
    }

    @MainActor @Test func exportOptionsPersistAndBadDataFallsBack() throws {
        let (defaults, suite) = try defaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        StyleStore(defaults: defaults).exportOptions = ExportOptions(format: .jpeg, size: .width(640))
        #expect(StyleStore(defaults: defaults).exportOptions.size == .width(640))
        defaults.set(Data("nonsense".utf8), forKey: StyleStore.stylesKey)
        #expect(StyleStore.load(defaults: defaults) == ShotStyle.builtIns)
    }
}
