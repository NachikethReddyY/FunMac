import AppKit

/// The menu bar icon: a symbol, optionally with a status dot in its corner.
///
/// Without a dot the image is a template, so macOS tints it for the menu bar.
/// With a dot the symbol is tinted to the label color by hand, and the dot is
/// drawn with a thin outline so it reads on light and dark bars alike.
public enum StatusIconImage {
    public static func make(symbol: String, dot: NSColor?, accessibility: String = "Ultra Mac") -> NSImage? {
        guard let base = NSImage(systemSymbolName: symbol, accessibilityDescription: accessibility) else {
            return nil
        }
        let size = base.size
        guard let dot else {
            base.isTemplate = true
            return base
        }
        let image = NSImage(size: size, flipped: false) { rect in
            base.draw(in: rect)
            NSColor.labelColor.set()
            rect.fill(using: .sourceAtop)

            let diameter = max(6, min(size.width, size.height) * 0.4)
            let dotRect = NSRect(x: rect.maxX - diameter, y: rect.minY, width: diameter, height: diameter)
            NSColor.windowBackgroundColor.setFill()
            NSBezierPath(ovalIn: dotRect.insetBy(dx: -1.5, dy: -1.5)).fill()
            dot.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    /// PNG bytes of the image, for checking how it draws.
    public static func pngData(of image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
