import CoreGraphics
import CoreImage
import Foundation

/// Turns screenshots into one styled image. Pure CoreGraphics, safe off the main thread.
public enum ShotComposer {
    /// The largest side of an exact-pixel or fixed-ratio canvas.
    private static let maxSide = 16_384
    private static let ciContext = CIContext()

    /// Renders `images` in `style`. `scale` is the screenshots' pixels per
    /// point and sizes corners and window chrome. Screenshots are scaled down
    /// to fit a fixed canvas but never enlarged. The frame in `style` is drawn
    /// as given: a window capture has its own title bar, so the caller passes
    /// `.none` for one when the frame `isWindowChrome`.
    public static func render(
        _ images: [CGImage], style: ShotStyle, wallpaper: CGImage? = nil, scale: CGFloat = 2
    ) -> CGImage? {
        guard !images.isEmpty, images.allSatisfy({ $0.width > 0 && $0.height > 0 }), scale > 0 else { return nil }

        guard let plan = plan(
            images.map { CGSize(width: $0.width, height: $0.height) }, style: style, scale: scale
        ) else { return nil }
        let (sizes, arrangement, needed, canvas) = (plan.framed, plan.arrangement, plan.needed, plan.canvas)
        let content = arrangement.size
        let fit = min(1, canvas.width / needed.width, canvas.height / needed.height)

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8,
                bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.translateBy(x: 0, y: canvas.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high

        drawBackdrop(style.backdrop, first: images[0], wallpaper: wallpaper,
                     bounds: CGRect(origin: .zero, size: canvas), context: context)

        let origin = CGPoint(
            x: ((canvas.width - content.width * fit) / 2).rounded(.down),
            y: ((canvas.height - content.height * fit) / 2).rounded(.down)
        )
        let strength = CGFloat(min(max(style.shadow, 0), 1))
        for (index, image) in images.enumerated() {
            let place = arrangement.origins[index]
            let size = sizes[index]
            context.saveGState()
            context.translateBy(x: origin.x + place.x * fit, y: origin.y + place.y * fit)
            context.scaleBy(x: fit, y: fit)
            if strength > 0 {
                // Shadows ignore the transform: they are in output pixels, y up.
                let reference = min(max(size.width, size.height), 2 * min(size.width, size.height)) * fit
                context.setShadow(
                    offset: CGSize(width: 0, height: -reference * 0.025 * strength),
                    blur: reference * 0.08 * strength,
                    color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.25 + 0.3 * strength)
                )
            }
            // One layer, so the whole framed shot casts a single shadow.
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            ShotFrames.draw(style.frame, image: image, title: style.browserTitle,
                            cornerRadius: CGFloat(max(0, style.cornerRadius)), scale: scale, in: context)
            context.endTransparencyLayer()
            context.restoreGState()
        }
        return context.makeImage()
    }

    /// The size `render` would give screenshots of these pixel sizes, without drawing.
    /// `ratioLimit` is the longest side of a fixed-ratio canvas.
    static func canvasSize(
        for imageSizes: [CGSize], style: ShotStyle, scale: CGFloat, ratioLimit: CGFloat = CGFloat(maxSide)
    ) -> CGSize? {
        plan(imageSizes, style: style, scale: scale, ratioLimit: ratioLimit)?.canvas
    }

    private struct Plan {
        /// Each screenshot's size with its frame.
        var framed: [CGSize]
        var arrangement: (size: CGSize, origins: [CGPoint])
        /// The content plus padding.
        var needed: CGSize
        var canvas: CGSize
    }

    private static func plan(
        _ imageSizes: [CGSize], style: ShotStyle, scale: CGFloat, ratioLimit: CGFloat = CGFloat(maxSide)
    ) -> Plan? {
        guard !imageSizes.isEmpty else { return nil }
        let framed = imageSizes.map {
            ShotFrames.contentInsets(for: style.frame, contentSize: $0, scale: scale).outer
        }
        let longest = framed.map { max($0.width, $0.height) }.max() ?? 0
        let gap = (longest * CGFloat(max(0, style.spacing))).rounded()
        let arrangement = arrange(framed, layout: style.layout, gap: gap)
        let content = arrangement.size
        let padding = (max(content.width, content.height) * CGFloat(min(max(style.padding, 0), 0.5))).rounded()
        let needed = CGSize(width: content.width + 2 * padding, height: content.height + 2 * padding)
        guard let canvas = canvasSize(style.canvas, holding: needed, ratioLimit: ratioLimit) else { return nil }
        return Plan(framed: framed, arrangement: arrangement, needed: needed, canvas: canvas)
    }

    /// Places items in a table, each centred in its cell.
    private static func arrange(_ sizes: [CGSize], layout: MultiLayout, gap: CGFloat) -> (size: CGSize, origins: [CGPoint]) {
        let count = sizes.count
        let columns = switch layout {
        case .row: count
        case .column: 1
        case .grid: Int(Double(count).squareRoot().rounded(.up))
        }
        let rows = (count + columns - 1) / columns
        var widths = [CGFloat](repeating: 0, count: columns)
        var heights = [CGFloat](repeating: 0, count: rows)
        for (index, size) in sizes.enumerated() {
            widths[index % columns] = max(widths[index % columns], size.width)
            heights[index / columns] = max(heights[index / columns], size.height)
        }
        let origins = sizes.enumerated().map { index, size in
            let column = index % columns
            let row = index / columns
            let x = widths[..<column].reduce(0, +) + CGFloat(column) * gap
            let y = heights[..<row].reduce(0, +) + CGFloat(row) * gap
            return CGPoint(x: x + ((widths[column] - size.width) / 2).rounded(.down),
                           y: y + ((heights[row] - size.height) / 2).rounded(.down))
        }
        let total = CGSize(width: widths.reduce(0, +) + CGFloat(columns - 1) * gap,
                           height: heights.reduce(0, +) + CGFloat(rows - 1) * gap)
        return (total, origins)
    }

    private static func canvasSize(_ canvas: CanvasSize, holding needed: CGSize, ratioLimit: CGFloat) -> CGSize? {
        switch canvas {
        case .fit:
            return CGSize(width: needed.width.rounded(.up), height: needed.height.rounded(.up))
        case .aspect(let width, let height):
            guard width > 0, height > 0 else { return nil }
            let ratio = CGFloat(width) / CGFloat(height)
            let size: CGSize
            if needed.width / needed.height > ratio {
                let across = needed.width.rounded(.up)
                size = CGSize(width: across, height: max(1, (across / ratio).rounded()))
            } else {
                let down = needed.height.rounded(.up)
                size = CGSize(width: max(1, (down * ratio).rounded()), height: down)
            }
            // A very tall screenshot in a wide ratio would otherwise ask for gigabytes.
            let limit = min(1, ratioLimit / max(size.width, size.height))
            return CGSize(width: max(1, (size.width * limit).rounded()), height: max(1, (size.height * limit).rounded()))
        case .pixels(let width, let height):
            guard width > 0, height > 0 else { return nil }
            return CGSize(width: min(width, maxSide), height: min(height, maxSide))
        }
    }

    private static func drawBackdrop(
        _ backdrop: Backdrop, first: CGImage, wallpaper: CGImage?, bounds: CGRect, context: CGContext
    ) {
        switch backdrop {
        case .none:
            break
        case .solid(let color):
            context.setFillColor(cgColor(color))
            context.fill(bounds)
        case .gradient(let stops, let angle):
            drawGradient(stops, angle: angle, bounds: bounds, context: context)
        case .wallpaper:
            guard let wallpaper, wallpaper.width > 0, wallpaper.height > 0 else {
                drawBackdrop(.defaultGradient, first: first, wallpaper: nil, bounds: bounds, context: context)
                return
            }
            let size = CGSize(width: wallpaper.width, height: wallpaper.height)
            context.saveGState()
            context.clip(to: bounds)
            ShotFrames.drawImage(wallpaper, in: ShotFrames.aspectRect(size, in: bounds, fill: true), context: context)
            context.restoreGState()
        case .blurred:
            guard let blurred = blur(first, filling: bounds.size) else {
                drawBackdrop(.defaultGradient, first: first, wallpaper: nil, bounds: bounds, context: context)
                return
            }
            ShotFrames.drawImage(blurred, in: bounds, context: context)
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.2))
            context.fill(bounds)
        }
    }

    private static func drawGradient(_ stops: [RGBA], angle: Double, bounds: CGRect, context: CGContext) {
        guard stops.count > 1 else {
            if let only = stops.first {
                context.setFillColor(cgColor(only))
                context.fill(bounds)
            }
            return
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(colorsSpace: space, colors: stops.map(cgColor) as CFArray, locations: nil)
        else { return }
        let radians = CGFloat(angle) * .pi / 180
        let direction = CGVector(dx: cos(radians), dy: sin(radians))
        // Long enough that the first and last stops land on opposite corners.
        let half = (abs(bounds.width * direction.dx) + abs(bounds.height * direction.dy)) / 2
        context.saveGState()
        context.clip(to: bounds)
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: bounds.midX - direction.dx * half, y: bounds.midY - direction.dy * half),
            end: CGPoint(x: bounds.midX + direction.dx * half, y: bounds.midY + direction.dy * half),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        context.restoreGState()
    }

    private static func blur(_ image: CGImage, filling size: CGSize) -> CGImage? {
        let target = CGRect(origin: .zero, size: size)
        let placed = ShotFrames.aspectRect(
            CGSize(width: image.width, height: image.height), in: target, fill: true
        )
        let factor = placed.width / CGFloat(image.width)
        let filled = CIImage(cgImage: image)
            .transformed(by: CGAffineTransform(scaleX: factor, y: factor))
            .transformed(by: CGAffineTransform(translationX: placed.minX, y: placed.minY))
            .cropped(to: target)
        let blurred = filled.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(size.width, size.height) * 0.03])
        return ciContext.createCGImage(blurred, from: target)
    }

    private static func cgColor(_ color: RGBA) -> CGColor {
        CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: color.a)
    }
}
