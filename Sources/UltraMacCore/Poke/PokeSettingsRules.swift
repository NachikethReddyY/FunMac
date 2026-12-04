import Foundation

/// Clamping rules shared by the settings form and the sound player, so a
/// value is kept in range no matter which side sets it.
public enum PokeSettingsRules {
    public static func volume(_ value: Double) -> Double {
        clamp(value, to: 0...1)
    }

    public static func size(_ value: Double) -> Double {
        clamp(value, to: PokeSettings.sizeRange)
    }

    public static func mood(_ value: Double) -> Double {
        clamp(value, to: 0...1)
    }

    /// Clamps to `range`. NaN has no position in a range, so it maps to the
    /// lower bound.
    public static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        guard !value.isNaN else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}
