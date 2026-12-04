import Foundation
import Testing
@testable import UltraMacCore

struct ShortcutStoreTests {
    private let combo = KeyCombo(keyCode: 35, modifiers: 4096)
    private let other = KeyCombo(keyCode: 17, modifiers: 2048)
    private let fallback = KeyCombo(keyCode: 0, modifiers: 0)

    // MARK: effective shortcut

    @Test func testAbsentKeyUsesDefault() {
        let store = ShortcutStore()
        #expect(store.effectiveShortcut(actionID: "x", default: fallback) == fallback)
        #expect(store.effectiveShortcut(actionID: "x", default: nil) == nil)
    }

    @Test func testOverrideWins() {
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: combo)
        #expect(store.effectiveShortcut(actionID: "x", default: fallback) == combo)
    }

    @Test func testNilOverrideMeansUnbound() {
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: nil)
        #expect(store.effectiveShortcut(actionID: "x", default: fallback) == nil)
        // Key is present, value nil — distinct from absent.
        #expect(store.overrides.keys.contains("x"))
    }

    @Test func testClearOverrideReturnsToDefault() {
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: combo)
        store.clearOverride(actionID: "x")
        #expect(store.effectiveShortcut(actionID: "x", default: fallback) == fallback)
        #expect(!store.overrides.keys.contains("x"))
    }

    @Test func testClearOverrideOnUnboundReturnsToDefault() {
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: nil)
        store.clearOverride(actionID: "x")
        #expect(store.effectiveShortcut(actionID: "x", default: fallback) == fallback)
    }

    @Test func testOverrideNilReplacesCombo() {
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: combo)
        store.setOverride(actionID: "x", combo: nil)
        #expect(store.effectiveShortcut(actionID: "x", default: fallback) == nil)
    }

    @Test func testClearOverrideUnknownIDIsNoOp() {
        var store = ShortcutStore()
        store.clearOverride(actionID: "nope")
        #expect(store.overrides.isEmpty)
    }

    @Test func testValueSemantics() {
        var store = ShortcutStore()
        let copy = store
        store.setOverride(actionID: "x", combo: combo)
        #expect(copy.overrides.isEmpty)
    }

    // MARK: persistence

    @Test func testRoundTripThroughUserDefaults() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var store = ShortcutStore()
        store.setOverride(actionID: "bound", combo: combo)
        store.setOverride(actionID: "unbound", combo: nil)
        // "defaulted" left absent.

        store.save(to: defaults)

        let reloaded = ShortcutStore(defaults: defaults)
        #expect(reloaded == store)
        #expect(reloaded.effectiveShortcut(actionID: "bound", default: nil) == combo)
        #expect(reloaded.effectiveShortcut(actionID: "unbound", default: fallback) == nil)
        #expect(reloaded.effectiveShortcut(actionID: "defaulted", default: fallback) == fallback)
    }

    @Test func testPersistedUnderDefaultsKeyAsJSON() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: combo)
        store.save(to: defaults)

        let data = try #require(defaults.data(forKey: ShortcutStore.defaultsKey))
        #expect(ShortcutStore.defaultsKey == "funmac.shortcutOverrides")
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json.keys.contains("x"))
        let entry = try #require(json["x"] as? [String: Any])
        #expect(entry["keyCode"] as? UInt32 == combo.keyCode)
        #expect(entry["modifiers"] as? UInt32 == combo.modifiers)
    }

    @Test func testUnboundPersistedAsNull() throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: nil)
        store.save(to: defaults)

        let data = try #require(defaults.data(forKey: ShortcutStore.defaultsKey))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json.keys.contains("x"))
        #expect(json["x"] is NSNull)

        let reloaded = ShortcutStore(defaults: defaults)
        #expect(reloaded.effectiveShortcut(actionID: "x", default: fallback) == nil)
    }

    @Test func testClearedOverrideRemovedFromPersistence() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: combo)
        store.clearOverride(actionID: "x")
        store.save(to: defaults)

        let reloaded = ShortcutStore(defaults: defaults)
        #expect(reloaded.effectiveShortcut(actionID: "x", default: fallback) == fallback)
    }

    @Test func testCorruptPersistedDataYieldsEmptyStore() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        defaults.set(Data([0xFF, 0x00, 0x13]), forKey: ShortcutStore.defaultsKey)
        let store = ShortcutStore(defaults: defaults)
        #expect(store.overrides.isEmpty)
    }

    @Test func testLoadConvenience() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        var store = ShortcutStore()
        store.setOverride(actionID: "x", combo: other)
        store.save(to: defaults)
        #expect(ShortcutStore.load(from: defaults) == store)
    }
}
