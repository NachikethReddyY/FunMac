import AppKit

/// Draws squiggles over other apps in one click-through window that never
/// takes the keyboard. Nothing is created until there is something to show.
@MainActor
public final class UnderlineOverlay: UnderlinePresenting {
    private var panel: NSPanel?

    public init() {}

    public func show(_ marks: [UnderlineMark]) {
        guard !marks.isEmpty else { return hide() }
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        let frame = Self.frame(for: marks)
        panel.setFrame(frame, display: false)
        if let view = panel.contentView as? SquiggleView {
            view.origin = frame.origin
            view.marks = marks
            view.needsDisplay = true
        }
        panel.orderFront(nil)
    }

    public func hide() {
        // A mark's id holds the flagged word, so none are kept while hidden.
        (panel?.contentView as? SquiggleView)?.marks = []
        panel?.orderOut(nil)
    }

    /// The union of every mark's band, grown by 2 pt to leave room for the stroke.
    static func frame(for marks: [UnderlineMark]) -> CGRect {
        marks.reduce(CGRect.null) { $0.union(Squiggle.band(under: $1.rect)) }
            .insetBy(dx: -2, dy: -2)
            .integral
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.sharingType = .none
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        // Ultra Mac is usually not the active app while these are up.
        panel.hidesOnDeactivate = false
        panel.contentView = SquiggleView()
        return panel
    }
}

private final class SquiggleView: NSView {
    var marks: [UnderlineMark] = []
    /// The window's origin, AppKit global coordinates.
    var origin = CGPoint.zero

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setLineWidth(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 2 : 1.2)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for mark in marks {
            let band = Squiggle.band(under: mark.rect)
            let color: NSColor = switch mark.kind {
            case .spelling: .systemRed
            case .grammar: .systemGreen
            }
            context.saveGState()
            context.translateBy(x: band.minX - origin.x, y: band.minY - origin.y)
            context.setStrokeColor(color.cgColor)
            context.addPath(Squiggle.path(in: band))
            context.strokePath()
            context.restoreGState()
        }
    }
}
