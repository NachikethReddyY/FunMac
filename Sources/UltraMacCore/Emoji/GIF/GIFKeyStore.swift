import Foundation

/// The person's KLIPY key. The key lives in the Keychain; a flag in
/// `UserDefaults` says whether there is one, so asking never prompts.
@MainActor
struct GIFKeyStore {
    /// Under `funmac.emoji.`, so "Delete Data" clears it.
    static let savedFlagKey = "funmac.emoji.gifKeySaved"

    struct InvalidKey: LocalizedError, Equatable {
        var errorDescription: String? { "That doesn't look like a KLIPY key." }
    }

    private let defaults: UserDefaults
    private let write: (String) throws -> Void
    private let read: () throws -> String

    init(
        defaults: UserDefaults,
        save: @escaping (String) throws -> Void = { try APIKeychain.save($0, for: KlipyAPI.keychainAddress) },
        read: @escaping () throws -> String = { try APIKeychain.read(for: KlipyAPI.keychainAddress) }
    ) {
        self.defaults = defaults
        write = save
        self.read = read
    }

    var hasKey: Bool { defaults.bool(forKey: Self.savedFlagKey) }

    /// An empty key removes the saved one.
    func save(_ key: String) throws {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.isEmpty || KlipyAPI.isValidKey(key) else { throw InvalidKey() }
        try write(key)
        if key.isEmpty {
            defaults.removeObject(forKey: Self.savedFlagKey)
        } else {
            defaults.set(true, forKey: Self.savedFlagKey)
        }
    }

    /// Empty when no key is saved.
    func readKey() throws -> String {
        let key = try read()
        if key.isEmpty { defaults.removeObject(forKey: Self.savedFlagKey) }
        return key
    }
}
