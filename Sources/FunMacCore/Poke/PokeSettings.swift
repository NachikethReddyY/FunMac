import Foundation

public enum PokeStyle: String, Codable, CaseIterable, Sendable {
    case glove
    case hand
    case paw
    case arrow
}

/// Persisted Poke preferences.
///
/// Values are clamped on the way in and on the way out of storage, so a
/// hand-edited or corrupt blob can never produce an unusable pointer.
public struct PokeSettings: Codable, Equatable, Sendable {
    public static let storageKey = "funmac.poke.settings"
    public static let sizeRange: ClosedRange<Double> = 24...96

    public var style: PokeStyle
    public var colorHex: String
    public var size: Double
    public var mood: Double
    public var flashes: Bool
    public var soundEnabled: Bool
    public var volume: Double
    public var soundChoice: PokeSoundChoice
    public var customSoundFile: String?

    public init(
        style: PokeStyle = .glove,
        colorHex: String = "#FF9500",
        size: Double = 48,
        mood: Double = 0.5,
        flashes: Bool = true,
        soundEnabled: Bool = true,
        volume: Double = 0.6,
        soundChoice: PokeSoundChoice = .pop,
        customSoundFile: String? = nil
    ) {
        self.style = style
        self.colorHex = colorHex
        self.size = Self.clamp(size, to: Self.sizeRange)
        self.mood = Self.clamp(mood, to: 0...1)
        self.flashes = flashes
        self.soundEnabled = soundEnabled
        self.volume = Self.clamp(volume, to: 0...1)
        self.soundChoice = soundChoice
        self.customSoundFile = customSoundFile
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            style: values.decode(PokeStyle.self, forKey: .style),
            colorHex: values.decode(String.self, forKey: .colorHex),
            size: values.decode(Double.self, forKey: .size),
            mood: values.decode(Double.self, forKey: .mood),
            flashes: values.decode(Bool.self, forKey: .flashes),
            soundEnabled: values.decode(Bool.self, forKey: .soundEnabled),
            volume: values.decode(Double.self, forKey: .volume),
            soundChoice: values.decodeIfPresent(PokeSoundChoice.self, forKey: .soundChoice) ?? .pop,
            customSoundFile: values.decodeIfPresent(String.self, forKey: .customSoundFile)
        )
    }

    /// Loads settings, falling back to defaults when nothing is stored or the
    /// stored data cannot be decoded.
    public static func load(from defaults: UserDefaults) -> PokeSettings {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(PokeSettings.self, from: data)
        else {
            return PokeSettings()
        }
        return decoded.sanitized()
    }

    public func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(sanitized()) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    private func sanitized() -> PokeSettings {
        PokeSettings(
            style: style,
            colorHex: colorHex,
            size: size,
            mood: mood,
            flashes: flashes,
            soundEnabled: soundEnabled,
            volume: volume,
            soundChoice: soundChoice,
            customSoundFile: customSoundFile
        )
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard !value.isNaN else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
