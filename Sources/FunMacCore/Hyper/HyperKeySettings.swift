import Foundation

/// What a lone tap of the Hyper key sends, when no other key is pressed while it is held.
///
/// The raw value is the stored name, so renaming a case changes what saved settings decode to.
public enum HyperKeyTapAction: String, CaseIterable, Codable, Sendable {
    case none
    case capsLock
    case escape
    case `return`
    case tab
    case delete

    /// Name shown in Settings.
    public var displayName: String {
        switch self {
        case .none: "Nothing"
        case .capsLock: "Caps Lock"
        case .escape: "Escape"
        case .return: "Return"
        case .tab: "Tab"
        case .delete: "Delete"
        }
    }

    /// The macOS virtual key code sent for the tap. `nil` for `.none`.
    public var keyCode: UInt16? {
        switch self {
        case .none: nil
        case .capsLock: 57
        case .escape: 53
        case .return: 36
        case .tab: 48
        case .delete: 51
        }
    }
}

/// Hyper Key settings, stored as JSON under `funmac.hyper.settings`.
public struct HyperKeySettings: Codable, Equatable, Sendable {
    /// `UserDefaults` key holding the JSON-encoded settings.
    public static let defaultsKey = "funmac.hyper.settings"

    /// The physical key that acts as Hyper. `nil` means Hyper is off.
    public var key: HyperKeyKey?
    /// Whether the chord includes ⇧ (⌃⌥⇧⌘) or not (⌃⌥⌘).
    public var includeShift: Bool
    /// Whether shortcut labels show the chord as ✦.
    public var replaceWithGlyph: Bool
    /// What a lone tap of the Hyper key sends. `.none` sends nothing.
    public var tapAction: HyperKeyTapAction
    /// The `hidutil` mapping from before Hyper was applied. Set only while
    /// Hyper is applied, so a crash leaves it behind for the next launch to restore.
    public var originalMapping: [HyperKeyMapping.Entry]?

    public init(
        key: HyperKeyKey? = nil,
        includeShift: Bool = true,
        replaceWithGlyph: Bool = true,
        tapAction: HyperKeyTapAction = .none,
        originalMapping: [HyperKeyMapping.Entry]? = nil
    ) {
        self.key = key
        self.includeShift = includeShift
        self.replaceWithGlyph = replaceWithGlyph
        self.tapAction = tapAction
        self.originalMapping = originalMapping
    }

    /// Missing fields fall back to their defaults, so partial data still loads.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decodeIfPresent(HyperKeyKey.self, forKey: .key)
        includeShift = try container.decodeIfPresent(Bool.self, forKey: .includeShift) ?? true
        replaceWithGlyph = try container.decodeIfPresent(Bool.self, forKey: .replaceWithGlyph) ?? true
        // An unknown stored name falls back to `.none` rather than failing the whole decode.
        tapAction = (try? container.decodeIfPresent(HyperKeyTapAction.self, forKey: .tapAction)) ?? .none
        originalMapping = try container.decodeIfPresent([HyperKeyMapping.Entry].self, forKey: .originalMapping)
    }

    /// Loads settings from `defaults`. Missing or undecodable data gives the defaults.
    public static func load(from defaults: UserDefaults, key: String = defaultsKey) -> HyperKeySettings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(HyperKeySettings.self, from: data) else {
            return HyperKeySettings()
        }
        return settings
    }

    /// Writes the settings to `defaults` under `key`.
    public func save(to defaults: UserDefaults, key: String = defaultsKey) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: key)
    }
}
