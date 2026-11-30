import Foundation

/// An sRGB color sampled from the screen, 0...255 per channel.
public struct SampledColor: Equatable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// `#RRGGBB`, uppercase.
    public var hex: String {
        String(format: "#%02X%02X%02X", red, green, blue)
    }

    /// `rgb(r, g, b)`, as used in CSS and design tools.
    public var rgbText: String {
        "rgb(\(red), \(green), \(blue))"
    }
}
