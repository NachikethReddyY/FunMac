import CoreGraphics
import CoreImage
import CoreText

/// Draws annotations onto a screenshot. Annotation coordinates are image
/// pixels with a top-left origin; the drawing context is flipped to match.
public enum AnnotationRenderer {
    private static let ciContext = CIContext()

    public static func render(base: CGImage, annotations: [Annotation]) -> CGImage? {
        let width = base.width
        let height = base.height
        guard width > 0, height > 0 else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.draw(base, in: CGRect(x: 0, y: 0, width: width, height: height))
        let stroke = max(2, CGFloat(height) / 200)
        let accent = CGColor(red: 1, green: 0.23, blue: 0.19, alpha: 1)

        for annotation in annotations {
            switch annotation {
            case .rectangle(let rect):
                context.setStrokeColor(accent)
                context.setLineWidth(stroke)
                context.stroke(flip(rect, height: height))

            case .highlight(let rect):
                context.setFillColor(CGColor(red: 1, green: 0.9, blue: 0, alpha: 0.35))
                context.fill(flip(rect, height: height))

            case .arrow(let from, let to):
                drawArrow(in: context, from: flip(from, height: height), to: flip(to, height: height),
                          color: accent, width: stroke, scale: stroke * 4)

            case .blur(let rect):
                drawBlur(in: context, base: base, rect: rect, height: height)

            case .step(let number, let point):
                drawStep(in: context, number: number, at: flip(point, height: height),
                         radius: max(12, CGFloat(height) / 40), color: accent)
            }
        }
        return context.makeImage()
    }

    private static func flip(_ rect: CGRect, height: Int) -> CGRect {
        CGRect(x: rect.minX, y: CGFloat(height) - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func flip(_ point: CGPoint, height: Int) -> CGPoint {
        CGPoint(x: point.x, y: CGFloat(height) - point.y)
    }

    private static func drawArrow(
        in context: CGContext, from: CGPoint, to: CGPoint, color: CGColor, width: CGFloat, scale: CGFloat
    ) {
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.move(to: from)
        context.addLine(to: to)
        context.strokePath()

        let angle = atan2(to.y - from.y, to.x - from.x)
        let spread: CGFloat = .pi / 7
        let left = CGPoint(x: to.x - scale * cos(angle - spread), y: to.y - scale * sin(angle - spread))
        let right = CGPoint(x: to.x - scale * cos(angle + spread), y: to.y - scale * sin(angle + spread))
        context.move(to: to)
        context.addLine(to: left)
        context.addLine(to: right)
        context.closePath()
        context.fillPath()
    }

    /// Pixelates the part of the base image under `rect` and draws it back in
    /// place. The rect is in top-left coordinates, as `base.cropping` expects.
    private static func drawBlur(in context: CGContext, base: CGImage, rect: CGRect, height: Int) {
        let bounds = CGRect(x: 0, y: 0, width: base.width, height: base.height)
        let clipped = rect.intersection(bounds).integral
        guard !clipped.isEmpty, let crop = base.cropping(to: clipped) else { return }
        let input = CIImage(cgImage: crop)
        let filter = CIFilter(name: "CIPixellate")
        filter?.setValue(input, forKey: kCIInputImageKey)
        filter?.setValue(max(8, clipped.width / 12), forKey: kCIInputScaleKey)
        guard let output = filter?.outputImage,
              let pixelated = ciContext.createCGImage(output, from: input.extent) else { return }
        context.draw(pixelated, in: flip(clipped, height: height))
    }

    private static func drawStep(
        in context: CGContext, number: Int, at center: CGPoint, radius: CGFloat, color: CGColor
    ) {
        let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        context.setFillColor(color)
        context.fillEllipse(in: circle)

        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, radius, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 1, green: 1, blue: 1, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "\(number)", attributes: attributes))
        let bounds = CTLineGetBoundsWithOptions(line, [])
        context.textPosition = CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 3)
        CTLineDraw(line, context)
    }
}
