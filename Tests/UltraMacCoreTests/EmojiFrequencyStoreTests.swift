import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct EmojiFrequencyStoreTests {
    private func defaults() -> UserDefaults {
        let suite = "EmojiFrequencyStoreTests.\(UUID().uuidString)"
        let value = UserDefaults(suiteName: suite)!
        value.removePersistentDomain(forName: suite)
        return value
    }

    @Test func countsDecayAndMutations() {
        let defaults = defaults()
        var now = Date(timeIntervalSince1970: 1_000_000)
        let store = EmojiFrequencyStore(defaults: defaults, now: { now })
        store.recordUse(of: "😀")
        store.recordUse(of: "😀")
        store.recordUse(of: "😂")
        #expect(store.frequent(limit: 2).first == "😀")
        #expect(store.scores["😀"] == 2)
        now.addTimeInterval(14 * 86_400)
        #expect(store.scores["😀"] == 1)
        store.remove("😀")
        #expect(store.scores["😀"] == nil)
        store.clear()
        #expect(store.frequent(limit: 5).isEmpty)
    }

    @Test func persistsAndCapsAtTwoHundred() {
        let defaults = defaults()
        let store = EmojiFrequencyStore(defaults: defaults)
        for value in 0..<201 { store.recordUse(of: String(UnicodeScalar(0x1F600 + value)!)) }
        #expect(store.scores.count == 200)
        let restored = EmojiFrequencyStore(defaults: defaults)
        #expect(restored.scores.count == 200)
    }
}
