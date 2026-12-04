import AppKit

/// A transparent strip along the top of the screen that floats over every app.
/// It never takes focus. The controller lets clicks through everywhere except
/// over a card.
final class ClotheslinePanel: NSPanel {
    static let height: CGFloat = 200

    init(content: NSView) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true
        ignoresMouseEvents = true
        contentView = content
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// The strip across the top of `screen`, just below the menu bar.
    static func frame(for screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        return NSRect(x: visible.minX, y: visible.maxY - height, width: visible.width, height: height)
    }
}
