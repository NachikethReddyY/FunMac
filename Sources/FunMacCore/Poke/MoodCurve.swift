/// Maps a 0...1 "mood" onto the parameters of a tap animation.
///
/// Everything is linear so the settings slider feels predictable.
public enum MoodCurve {
    /// How much the hand scales up on a tap: 1.0 (shy) ... 1.8 (in your face).
    public static func tapScale(mood: Double) -> Double {
        interpolate(mood, from: 1.0, to: 1.8)
    }

    /// How far the hand rotates on a tap, in degrees: 8 ... 40.
    public static func tapAngle(mood: Double) -> Double {
        interpolate(mood, from: 8, to: 40)
    }

    /// Radius of the flash ring, as a multiple of the pointer size: 0.6 ... 1.6.
    public static func ringRadius(mood: Double) -> Double {
        interpolate(mood, from: 0.6, to: 1.6)
    }

    private static func interpolate(_ mood: Double, from low: Double, to high: Double) -> Double {
        low + (high - low) * clamped(mood)
    }

    private static func clamped(_ mood: Double) -> Double {
        guard !mood.isNaN else { return 0 }
        return min(max(mood, 0), 1)
    }
}
