import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct GIFKeyStoreTests {
    private final class FakeKeychain {
        var key = ""
        var saves: [String] = []
        var reads = 0
        var failure: (any Error)?
    }

    private struct Locked: Error {}

    private func makeStore() -> (GIFKeyStore, FakeKeychain, UserDefaults) {
        let defaults = UserDefaults(suiteName: "GIFKeyStoreTests.\(UUID().uuidString)")!
        let keychain = FakeKeychain()
        let store = GIFKeyStore(
            defaults: defaults,
            save: {
                if let failure = keychain.failure { throw failure }
                keychain.saves.append($0)
                keychain.key = $0
            },
            read: {
                keychain.reads += 1
                if let failure = keychain.failure { throw failure }
                return keychain.key
            }
        )
        return (store, keychain, defaults)
    }

    @Test func savingTrimsAndSetsTheFlag() throws {
        let (store, keychain, defaults) = makeStore()
        #expect(!store.hasKey)
        try store.save("  abcDEF12-_ \n")
        #expect(keychain.key == "abcDEF12-_")
        #expect(store.hasKey)
        #expect(defaults.bool(forKey: GIFKeyStore.savedFlagKey))
        #expect(keychain.reads == 0)
        #expect(try store.readKey() == "abcDEF12-_")
    }

    @Test func savingNothingRemovesTheKey() throws {
        let (store, keychain, defaults) = makeStore()
        try store.save("abcdefgh")
        try store.save("   ")
        #expect(keychain.saves == ["abcdefgh", ""])
        #expect(!store.hasKey)
        #expect(defaults.object(forKey: GIFKeyStore.savedFlagKey) == nil)
    }

    @Test(arguments: ["short", "has space inside", "abcdefgh/../x", "abcdefgh?q=1", String(repeating: "a", count: 129)])
    func anInvalidKeySavesNothing(key: String) throws {
        let (store, keychain, _) = makeStore()
        try store.save("abcdefgh")
        #expect(throws: GIFKeyStore.InvalidKey()) { try store.save(key) }
        #expect(keychain.saves == ["abcdefgh"])
        #expect(store.hasKey)
    }

    @Test func aFailedWriteLeavesTheFlagAlone() {
        let (store, keychain, _) = makeStore()
        keychain.failure = Locked()
        #expect(throws: Locked.self) { try store.save("abcdefgh") }
        #expect(!store.hasKey)
    }

    @Test func anEmptyReadClearsAStaleFlag() throws {
        let (store, keychain, defaults) = makeStore()
        defaults.set(true, forKey: GIFKeyStore.savedFlagKey)
        #expect(store.hasKey)
        #expect(keychain.reads == 0)
        #expect(try store.readKey() == "")
        #expect(!store.hasKey)
    }

    @Test func aFailedReadKeepsTheFlag() throws {
        let (store, keychain, _) = makeStore()
        try store.save("abcdefgh")
        keychain.failure = Locked()
        #expect(throws: Locked.self) { try store.readKey() }
        #expect(store.hasKey)
    }

    @Test func theFlagIsErasedWithTheModuleData() {
        #expect(GIFKeyStore.savedFlagKey.hasPrefix("funmac.\(EmojiModule.moduleID)."))
    }
}
