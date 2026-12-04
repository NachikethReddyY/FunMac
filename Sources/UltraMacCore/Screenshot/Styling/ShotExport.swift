import CoreGraphics
import Foundation

/// Resizes and encodes styled images.
public enum ShotExport {
    private static let sides: ClosedRange<Double> = 16...16_384

    /// The image at the asked size, keeping its proportions. A width or long
    /// edge outside 16 to 16,384 pixels is clamped.
    public static func resized(_ image: CGImage, to size: ExportOptions.Size) -> CGImage {
        let width = Double(image.width)
        let height = Double(image.height)
        let long = max(width, height)
        guard long > 0 else { return image }
        var factor: Double
        switch size {
        case .original:
            return image
        case .width(let target):
            factor = clamp(Double(target)) / width
        case .longEdge(let target):
            factor = clamp(Double(target)) / long
        case .scale(let scale):
            guard scale.isFinite else { return image }
            factor = clamp(long * scale) / long
        }
        // A narrow, tall image must not grow past the limit on its other side.
        factor = min(factor, max(sides.upperBound, long) / long)
        let newWidth = max(1, Int((width * factor).rounded()))
        let newHeight = max(1, Int((height * factor).rounded()))
        if newWidth == image.width, newHeight == image.height { return image }
        return redrawn(image, width: newWidth, height: newHeight, background: nil) ?? image
    }

    /// The encoded file, resized to `options.size`: pass the full-size image.
    /// JPEG has no transparency, so it is flattened onto white.
    public static func data(_ image: CGImage, options: ExportOptions) -> Data? {
        let sized = resized(image, to: options.size)
        switch options.format {
        case .png:
            return ImageEncoder.encode(sized, as: .png)
        case .jpeg:
            guard let flat = redrawn(
                sized, width: sized.width, height: sized.height,
                background: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            ) else { return nil }
            return ImageEncoder.encode(flat, as: .jpeg, quality: min(max(options.jpegQuality, 0), 1))
        }
    }

    public static func fileExtension(_ options: ExportOptions) -> String {
        switch options.format {
        case .png: ImageFormat.png.fileExtension
        case .jpeg: ImageFormat.jpeg.fileExtension
        }
    }

    /// Redraws in sRGB. With a background the result has no alpha channel.
    private static func redrawn(_ image: CGImage, width: Int, height: Int, background: CGColor?) -> CGImage? {
        let alpha: CGImageAlphaInfo = background == nil ? .premultipliedLast : .noneSkipLast
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: alpha.rawValue
              ) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        if let background {
            context.setFillColor(background)
            context.fill(bounds)
        }
        context.interpolationQuality = .high
        context.draw(image, in: bounds)
        return context.makeImage()
    }

    private static func clamp(_ side: Double) -> Double {
        min(max(side, sides.lowerBound), sides.upperBound)
    }
}
