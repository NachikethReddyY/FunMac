import AppKit
import CoreGraphics

/// A screenshot that floats above other windows. Drag it anywhere; press
/// Escape while it is focused to close it.
@MainActor
public final class PinnedShotController {
    private var panels: [PinnedPanel] = []

    public init() {}

    public func pin(_ image: CGImage, backingScale: CGFloat) {
        let maxWidth: CGFloat = 640
        var size = NSSize(width: CGFloat(image.width) / backingScale, height: CGFloat(image.height) / backingScale)
        if size.width > maxWidth {
            let ratio = maxWidth / size.width
            size = NSSize(width: maxWidth, height: size.height * ratio)
        }
        let panel = PinnedPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.onEscape = { [weak self, weak panel] in
            guard let panel else { return }
            self?.remove(panel)
        }

        let imageView = NSImageView(image: NSImage(cgImage: image, size: size))
        imageView.imageScaling = .scaleProportionallyUpOrDown
        panel.contentView = imageView

        let mouse = NSEvent.mouseLocation
        panel.setFrameOrigin(NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2))
        panel.orderFrontRegardless()
        panel.makeKey()
        panels.append(panel)
    }

    private func remove(_ panel: PinnedPanel) {
        panel.orderOut(nil)
        panels.removeAll { $0 === panel }
    }
}

final class PinnedPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
        } else {
            super.keyDown(with: event)
        }
    }
}
