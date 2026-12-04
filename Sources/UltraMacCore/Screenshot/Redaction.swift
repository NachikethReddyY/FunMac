import CoreGraphics

/// A line of text found on screen, with its box in Vision's normalized
/// coordinates (0...1, bottom-left origin).
public struct TextLine: Equatable, Sendable {
    public let text: String
    public let box: CGRect

    public init(text: String, box: CGRect) {
        self.text = text
        self.box = box
    }
}

public enum Redaction {
    /// Pixel rects (top-left origin) of every line that holds sensitive data.
    public static func sensitiveRects(in lines: [TextLine], imageWidth: Int, imageHeight: Int) -> [CGRect] {
        lines
            .filter { SensitiveDataDetector.containsSensitive($0.text) }
            .map { TextRegions.pixelRect(normalized: $0.box, imageWidth: imageWidth, imageHeight: imageHeight) }
    }
}
