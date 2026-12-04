import CoreGraphics
import CoreText
import Foundation

/// Draws the surrounds around screenshots, with our own paths only.
///
/// Every size and rect here is in pixels with a top-left origin, and drawing
/// expects a context flipped to match.
public enum ShotFrames {
    private static let windowBar: CGFloat = 28
    private static let browserToolbar: CGFloat = 36
    /// Width over height of a phone screen. Screenshots in this range are not cropped.
    private static let phoneAspects: ClosedRange<CGFloat> = 0.42...0.57
    private static let laptopAspect: CGFloat = 1.6

    /// The framed size of a screenshot and where its screen area sits inside it.
    ///
    /// A phone crops screenshots that are not phone shaped; a laptop has a
    /// 16:10 screen that the whole screenshot fits inside. Neither enlarges it.
    public static func contentInsets(
        for frame: ShotFrame, contentSize: CGSize, scale: CGFloat
    ) -> (outer: CGSize, screen: CGRect) {
        let width = contentSize.width
        let height = contentSize.height
        switch frame {
        case .none:
            return (contentSize, CGRect(origin: .zero, size: contentSize))

        case .windowLight, .windowDark, .browserLight, .browserDark:
            let isBrowser = frame == .browserLight || frame == .browserDark
            let bar = ((windowBar + (isBrowser ? browserToolbar : 0)) * scale).rounded()
            return (CGSize(width: width, height: height + bar), CGRect(x: 0, y: bar, width: width, height: height))

        case .phone:
            let aspect = min(max(width / height, phoneAspects.lowerBound), phoneAspects.upperBound)
            let screen = width / height > aspect
                ? CGSize(width: max(1, (height * aspect).rounded()), height: height)
                : CGSize(width: width, height: max(1, (width / aspect).rounded()))
            let bezel = max(2, (screen.width * 0.04).rounded())
            let button = max(1, (screen.width * 0.012).rounded())
            return (
                CGSize(width: screen.width + 2 * (bezel + button), height: screen.height + 2 * bezel),
                CGRect(x: bezel + button, y: bezel, width: screen.width, height: screen.height)
            )

        case .tablet:
            let bezel = max(2, (min(width, height) * 0.05).rounded())
            return (
                CGSize(width: width + 2 * bezel, height: height + 2 * bezel),
                CGRect(x: bezel, y: bezel, width: width, height: height)
            )

        case .laptop:
            let screen = width / height > laptopAspect
                ? CGSize(width: width, height: (width / laptopAspect).rounded())
                : CGSize(width: (height * laptopAspect).rounded(), height: height)
            let bezel = max(2, (screen.width * 0.015).rounded())
            let chin = (bezel * 1.8).rounded()
            let base = max(3, (screen.width * 0.035).rounded())
            let lidWidth = screen.width + 2 * bezel
            let baseWidth = (lidWidth * 1.16).rounded()
            let side = ((baseWidth - lidWidth) / 2).rounded()
            return (
                CGSize(width: lidWidth + 2 * side, height: bezel + screen.height + chin + base),
                CGRect(x: side + bezel, y: bezel, width: screen.width, height: screen.height)
            )
        }
    }

    /// Draws one framed screenshot with its top-left corner at the origin.
    static func draw(
        _ frame: ShotFrame, image: CGImage, title: String, cornerRadius: CGFloat, scale: CGFloat,
        in context: CGContext
    ) {
        let contentSize = CGSize(width: image.width, height: image.height)
        let (outer, screen) = contentInsets(for: frame, contentSize: contentSize, scale: scale)
        let bounds = CGRect(origin: .zero, size: outer)
        context.saveGState()
        defer { context.restoreGState() }

        switch frame {
        case .none:
            context.addPath(rounded(bounds, radius: cornerRadius * scale))
            context.clip()
            drawImage(image, in: screen, context: context)
        case .windowLight, .windowDark, .browserLight, .browserDark:
            drawWindow(frame, image: image, title: title, bounds: bounds, screen: screen,
                       radius: cornerRadius * scale, scale: scale, context: context)
        case .phone:
            drawPhone(image: image, bounds: bounds, screen: screen, context: context)
        case .tablet:
            drawTablet(image: image, bounds: bounds, screen: screen, context: context)
        case .laptop:
            drawLaptop(image: image, bounds: bounds, screen: screen, context: context)
        }
    }

    /// Draws an image upright in a flipped context.
    static func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    /// A rect of `size` scaled to fill or fit `target`, centred on it.
    static func aspectRect(_ size: CGSize, in target: CGRect, fill: Bool) -> CGRect {
        let x = target.width / size.width
        let y = target.height / size.height
        let factor = fill ? max(x, y) : min(x, y)
        let width = size.width * factor
        let height = size.height * factor
        return CGRect(x: target.midX - width / 2, y: target.midY - height / 2, width: width, height: height)
    }

    static func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let limit = max(0, min(radius, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect, cornerWidth: limit, cornerHeight: limit, transform: nil)
    }

    private static func gray(_ white: CGFloat, alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: white, green: white, blue: white, alpha: alpha)
    }

    private static func fill(_ path: CGPath, _ color: CGColor, context: CGContext) {
        context.setFillColor(color)
        context.addPath(path)
        context.fillPath()
    }

    private static func drawWindow(
        _ frame: ShotFrame, image: CGImage, title: String, bounds: CGRect, screen: CGRect,
        radius: CGFloat, scale: CGFloat, context: CGContext
    ) {
        let dark = frame == .windowDark || frame == .browserDark
        context.saveGState()
        context.addPath(rounded(bounds, radius: radius))
        context.clip()

        context.setFillColor(gray(dark ? 0.17 : 0.93))
        context.fill(CGRect(x: 0, y: 0, width: bounds.width, height: screen.minY))

        let dot = 12 * scale
        let lights = [
            CGColor(srgbRed: 0.95, green: 0.39, blue: 0.36, alpha: 1),
            CGColor(srgbRed: 0.96, green: 0.74, blue: 0.27, alpha: 1),
            CGColor(srgbRed: 0.35, green: 0.77, blue: 0.35, alpha: 1),
        ]
        for (index, color) in lights.enumerated() {
            context.setFillColor(color)
            context.fillEllipse(in: CGRect(
                x: 12 * scale + CGFloat(index) * 20 * scale, y: (windowBar * scale - dot) / 2,
                width: dot, height: dot
            ))
        }

        if frame == .browserLight || frame == .browserDark {
            drawToolbar(title: title, dark: dark, width: bounds.width, scale: scale, context: context)
        }

        context.setFillColor(gray(dark ? 0 : 0.82))
        context.fill(CGRect(x: 0, y: screen.minY - 1, width: bounds.width, height: 1))
        drawImage(image, in: screen, context: context)
        context.restoreGState()

        context.setStrokeColor(dark ? gray(1, alpha: 0.18) : gray(0, alpha: 0.15))
        context.setLineWidth(1)
        context.addPath(rounded(bounds.insetBy(dx: 0.5, dy: 0.5), radius: radius))
        context.strokePath()
    }

    private static func drawToolbar(title: String, dark: Bool, width: CGFloat, scale: CGFloat, context: CGContext) {
        let middle = (windowBar + browserToolbar / 2) * scale
        context.setStrokeColor(gray(dark ? 0.65 : 0.4))
        context.setLineWidth(1.5 * scale)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        // Back points left from x 16, forward points right from x 38.
        for (tip, tail) in [(CGFloat(16), CGFloat(21)), (CGFloat(43), CGFloat(38))] {
            context.move(to: CGPoint(x: tail * scale, y: middle - 5 * scale))
            context.addLine(to: CGPoint(x: tip * scale, y: middle))
            context.addLine(to: CGPoint(x: tail * scale, y: middle + 5 * scale))
            context.strokePath()
        }

        let field = CGRect(x: 58 * scale, y: middle - 12 * scale, width: width - 70 * scale, height: 24 * scale)
        guard field.width > field.height else { return }
        fill(rounded(field, radius: 7 * scale), gray(dark ? 0.27 : 1), context: context)
        guard !title.isEmpty,
              let font = CTFontCreateUIFontForLanguage(.system, 12 * scale, nil) else { return }
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): gray(dark ? 0.85 : 0.25),
        ]
        let full = CTLineCreateWithAttributedString(NSAttributedString(string: title, attributes: attributes))
        let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
        let room = field.width - 20 * scale
        guard room > 0, let line = CTLineCreateTruncatedLine(full, Double(room), .end, ellipsis) else { return }
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let textWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: field.midX - textWidth / 2, y: field.midY + (ascent - descent) / 2)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private static func drawPhone(image: CGImage, bounds: CGRect, screen: CGRect, context: CGContext) {
        // The bezel is what is left above the screen; the side buttons stick out past the body.
        let bezel = screen.minY
        let button = screen.minX - bezel
        let body = bounds.insetBy(dx: button, dy: 0)
        let radius = body.width * 0.14
        for rect in [
            CGRect(x: 0, y: body.height * 0.22, width: button * 2, height: body.height * 0.1),
            CGRect(x: body.maxX - button, y: body.height * 0.27, width: button * 2, height: body.height * 0.14),
        ] {
            fill(rounded(rect, radius: button), gray(0.24), context: context)
        }
        fill(rounded(body, radius: radius), gray(0.08), context: context)
        context.setStrokeColor(gray(0.32))
        context.setLineWidth(max(1, bezel * 0.15))
        context.addPath(rounded(body.insetBy(dx: bezel * 0.08, dy: bezel * 0.08), radius: radius))
        context.strokePath()

        drawScreen(image, in: screen, radius: radius - bezel, fill: true, context: context)

        let pill = CGSize(width: screen.width * 0.28, height: screen.width * 0.075)
        let cutout = CGRect(x: screen.midX - pill.width / 2, y: screen.minY + screen.width * 0.025,
                            width: pill.width, height: pill.height)
        fill(rounded(cutout, radius: pill.height / 2), gray(0), context: context)
    }

    private static func drawTablet(image: CGImage, bounds: CGRect, screen: CGRect, context: CGContext) {
        let bezel = screen.minX
        fill(rounded(bounds, radius: bezel * 1.8), gray(0.09), context: context)
        context.setStrokeColor(gray(0.32))
        context.setLineWidth(max(1, bezel * 0.08))
        context.addPath(rounded(bounds.insetBy(dx: bezel * 0.04, dy: bezel * 0.04), radius: bezel * 1.8))
        context.strokePath()
        drawScreen(image, in: screen, radius: bezel * 0.5, fill: true, context: context)
        let dot = bezel * 0.28
        context.setFillColor(gray(0.28))
        context.fillEllipse(in: CGRect(x: bounds.midX - dot / 2, y: (bezel - dot) / 2, width: dot, height: dot))
    }

    private static func drawLaptop(image: CGImage, bounds: CGRect, screen: CGRect, context: CGContext) {
        let bezel = screen.minY
        let baseHeight = max(3, (screen.width * 0.035).rounded())
        let baseTop = bounds.height - baseHeight
        let lid = CGRect(x: screen.minX - bezel, y: 0, width: screen.width + 2 * bezel, height: baseTop)
        fill(rounded(lid, radius: bezel * 1.8), gray(0.07), context: context)
        context.setFillColor(gray(0))
        context.fill(screen)
        drawScreen(image, in: screen, radius: 0, fill: false, context: context)

        let notch = CGSize(width: screen.width * 0.11, height: screen.height * 0.025)
        let cutout = CGRect(x: screen.midX - notch.width / 2, y: screen.minY - notch.height,
                            width: notch.width, height: notch.height * 2)
        fill(rounded(cutout, radius: notch.height * 0.45), gray(0.07), context: context)

        // The base: a flat trapezoid, wider at the bottom, with a thumb notch.
        let inset = (bounds.width - lid.width) * 0.3
        let base = CGMutablePath()
        base.move(to: CGPoint(x: inset, y: baseTop))
        base.addLine(to: CGPoint(x: bounds.width - inset, y: baseTop))
        base.addLine(to: CGPoint(x: bounds.width, y: bounds.height - baseHeight * 0.3))
        base.addQuadCurve(to: CGPoint(x: bounds.width - baseHeight, y: bounds.height),
                          control: CGPoint(x: bounds.width, y: bounds.height))
        base.addLine(to: CGPoint(x: baseHeight, y: bounds.height))
        base.addQuadCurve(to: CGPoint(x: 0, y: bounds.height - baseHeight * 0.3),
                          control: CGPoint(x: 0, y: bounds.height))
        base.closeSubpath()
        fill(base, gray(0.72), context: context)
        let thumb = CGRect(x: bounds.midX - lid.width * 0.08, y: baseTop - baseHeight * 0.4,
                           width: lid.width * 0.16, height: baseHeight * 0.8)
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: baseTop, width: bounds.width, height: baseHeight))
        fill(rounded(thumb, radius: baseHeight * 0.4), gray(0.55), context: context)
        context.restoreGState()
    }

    private static func drawScreen(
        _ image: CGImage, in screen: CGRect, radius: CGFloat, fill: Bool, context: CGContext
    ) {
        context.saveGState()
        context.addPath(rounded(screen, radius: radius))
        context.clip()
        let size = CGSize(width: image.width, height: image.height)
        drawImage(image, in: aspectRect(size, in: screen, fill: fill), context: context)
        context.restoreGState()
    }
}
