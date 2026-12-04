import Foundation

/// Pure conversion between `#RRGGBB` strings and sRGB components in 0...1.
///
/// Anything that does not parse as six hex digits becomes white, which is
/// the default colour, so a bad stored value still produces a visible hand.
public enum PokeColorHex {
    public struct RGB: Equatable, Sendable {
        public var red: Double
        public var green: Double
        public var blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = PokeSettingsRules.clamp(red, to: 0...1)
            self.green = PokeSettingsRules.clamp(green, to: 0...1)
            self.blue = PokeSettingsRules.clamp(blue, to: 0...1)
        }

        public static let white = RGB(red: 1, green: 1, blue: 1)
    }

    public static func parse(_ hex: String) -> RGB {
        var digits = Substring(hex.trimmingCharacters(in: .whitespacesAndNewlines))
        if digits.hasPrefix("#") {
            digits = digits.dropFirst()
        }
        guard digits.count == 6,
              digits.allSatisfy(\.isHexDigit),
              let value = UInt32(digits, radix: 16)
        else {
            return .white
        }
        return RGB(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    /// Formats as uppercase `#RRGGBB`, rounding each channel to the nearest
    /// 8-bit value.
    public static func format(_ rgb: RGB) -> String {
        let channels = [rgb.red, rgb.green, rgb.blue].map { component in
            Int((component * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", channels[0], channels[1], channels[2])
    }
}
