import Foundation

/// Bookkeeping of which `HotkeyToken`s are currently held, per module.
///
/// Pure ownership tracking: callers pass tokens back to `HotkeyServing.unregister`.
/// Keyed by `moduleID`, then by a caller-chosen key (e.g. action id).
@MainActor
public struct HotkeyBindings {
    private var tokensByModule: [String: [String: HotkeyToken]] = [:]

    public init() {}

    /// The token held for `key` in `moduleID`, if any.
    public func token(moduleID: String, key: String) -> HotkeyToken? {
        tokensByModule[moduleID]?[key]
    }

    /// Whether `moduleID` currently holds a token for `key`.
    public func isBound(moduleID: String, key: String) -> Bool {
        token(moduleID: moduleID, key: key) != nil
    }

    /// Every token currently held by `moduleID`.
    public func tokens(moduleID: String) -> [HotkeyToken] {
        Array((tokensByModule[moduleID] ?? [:]).values)
    }

    /// Records `token` for `key` in `moduleID`, replacing any previous token.
    /// The replaced token is returned so the caller can unregister it.
    @discardableResult
    public mutating func add(_ token: HotkeyToken, moduleID: String, key: String) -> HotkeyToken? {
        let previous = tokensByModule[moduleID]?[key]
        tokensByModule[moduleID, default: [:]][key] = token
        return previous
    }

    /// Removes and returns the token for `key` in `moduleID`, if any.
    @discardableResult
    public mutating func remove(moduleID: String, key: String) -> HotkeyToken? {
        tokensByModule[moduleID]?.removeValue(forKey: key)
    }

    /// Removes and returns every token held by `moduleID`.
    public mutating func removeAll(moduleID: String) -> [HotkeyToken] {
        let tokens = tokens(moduleID: moduleID)
        tokensByModule[moduleID] = nil
        return tokens
    }
}
