import Foundation

/// Per-action shortcut overrides, persisted as JSON in `UserDefaults`.
///
/// A pure value type. Each `actionID` maps to an override:
/// - absent key → use the action's default shortcut,
/// - key present with a `KeyCombo` → that combo wins,
/// - key present with `nil` → explicitly unbound.
public struct ShortcutStore: Equatable {
    /// `UserDefaults` key holding the JSON-encoded overrides.
    public static let defaultsKey = "funmac.shortcutOverrides"

    /// `[actionID: KeyCombo?]`. `nil` value = unbound; absent key = default.
    public private(set) var overrides: [String: KeyCombo?]

    public init(overrides: [String: KeyCombo?] = [:]) {
        self.overrides = overrides
    }

    // MARK: Effective shortcut

    /// The shortcut for `actionID`: the override if set (`nil` = unbound),
    /// otherwise `defaultShortcut`.
    public func effectiveShortcut(actionID: String, default defaultShortcut: KeyCombo?) -> KeyCombo? {
        if let override = overrides[actionID] { return override }
        return defaultShortcut
    }

    // MARK: Mutation

    /// Sets an override. `combo == nil` marks the action explicitly unbound.
    public mutating func setOverride(actionID: String, combo: KeyCombo?) {
        // updateValue keeps the key when `combo` is nil (nil value = unbound).
        overrides.updateValue(combo, forKey: actionID)
    }

    /// Removes any override for `actionID`; it falls back to the default.
    public mutating func clearOverride(actionID: String) {
        overrides.removeValue(forKey: actionID)
    }

    /// Convenience: `setOverride` then `save(to:key:)`.
    public mutating func setOverride(
        actionID: String,
        combo: KeyCombo?,
        in defaults: UserDefaults,
        key: String = ShortcutStore.defaultsKey
    ) {
        setOverride(actionID: actionID, combo: combo)
        save(to: defaults, key: key)
    }

    /// Convenience: `clearOverride` then `save(to:key:)`.
    public mutating func clearOverride(
        actionID: String,
        in defaults: UserDefaults,
        key: String = ShortcutStore.defaultsKey
    ) {
        clearOverride(actionID: actionID)
        save(to: defaults, key: key)
    }

    // MARK: Persistence

    /// Loads overrides persisted under `key` in `defaults`. Missing or
    /// undecodable data yields an empty store.
    public init(defaults: UserDefaults, key: String = ShortcutStore.defaultsKey) {
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([String: KeyCombo?].self, from: data) {
            self.overrides = decoded
        } else {
            self.overrides = [:]
        }
    }

    /// Convenience for `init(defaults:key:)`.
    public static func load(from defaults: UserDefaults, key: String = ShortcutStore.defaultsKey) -> ShortcutStore {
        ShortcutStore(defaults: defaults, key: key)
    }

    /// Persists overrides as JSON under `key` in `defaults`.
    public func save(to defaults: UserDefaults, key: String = ShortcutStore.defaultsKey) {
        guard let data = try? JSONEncoder().encode(overrides) else { return }
        defaults.set(data, forKey: key)
    }
}
