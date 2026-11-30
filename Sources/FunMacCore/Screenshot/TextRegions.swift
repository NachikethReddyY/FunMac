import CoreGraphics

public enum TextRegions {
    /// Vision reports boxes normalized to 0...1 with a bottom-left origin. This
    /// converts one to image pixels with a top-left origin.
    public static func pixelRect(normalized box: CGRect, imageWidth: Int, imageHeight: Int) -> CGRect {
        let width = CGFloat(imageWidth)
        let height = CGFloat(imageHeight)
        return CGRect(
            x: box.minX * width,
            y: (1 - box.maxY) * height,
            width: box.width * width,
            height: box.height * height
        )
    }
}
