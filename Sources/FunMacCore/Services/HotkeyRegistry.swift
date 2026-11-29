import Foundation

/// A claimed hotkey. Pass it back to `release` to free the combo.
public struct HotkeyToken: Hashable {
    /// Identity of this claim. Two claims never share a token.
    public let id: UUID
    /// The combo this token holds.
    public let combo: KeyCombo

    init(id: UUID = UUID(), combo: KeyCombo) {
        self.id = id
        self.combo = combo
    }
}

public enum HotkeyError: Error {
    /// Another owner already holds the combo.
    case conflict(owner: String)
    /// The system refused to register the combo (`OSStatus` from Carbon).
    case systemRejected(OSStatus)
}

/// Pure ownership bookkeeping for global hotkeys.
///
/// No Carbon here: `HotkeyService` asks this registry who owns what, then
/// registers the winning combo with the system.
public final class HotkeyRegistry {
    private var ownersByCombo: [KeyCombo: String] = [:]
    private var combosByToken: [UUID: KeyCombo] = [:]

    public init() {}

    /// Claims `combo` for `owner`.
    ///
    /// - Throws: `HotkeyError.conflict(owner:)` naming the current owner when
    ///   the combo is already claimed.
    public func claim(_ combo: KeyCombo, owner: String) throws -> HotkeyToken {
        if let existingOwner = ownersByCombo[combo] {
            throw HotkeyError.conflict(owner: existingOwner)
        }
        let token = HotkeyToken(combo: combo)
        ownersByCombo[combo] = owner
        combosByToken[token.id] = combo
        return token
    }

    /// Releases a claim. Releasing an unknown or already released token is a
    /// no-op, so a double release cannot free someone else's combo.
    public func release(_ token: HotkeyToken) {
        guard let combo = combosByToken.removeValue(forKey: token.id) else { return }
        ownersByCombo.removeValue(forKey: combo)
    }
}
