import AppKit

/// Full-screen overlay for choosing what to capture. One transparent panel per
/// screen. Crosshair guides run edge to edge through the cursor, so a selection
/// can be lined up with content. Escape cancels.
@MainActor
public final class SelectionOverlay {
    public enum Mode {
        /// Drag a rectangle.
        case region
        /// Hover to highlight a window and click it.
        case window([WindowCandidate])
        /// Click a point to sample its color.
        case color
    }

    public enum Result {
        case region(screen: NSScreen, rect: CGRect)
        case window(WindowCandidate)
        case color(screen: NSScreen, point: CGPoint)
        case cancelled
    }

    private let mode: Mode
    private let completion: (Result) -> Void
    private var panels: [OverlayPanel] = []
    private var finished = false

    public init(mode: Mode, completion: @escaping (Result) -> Void) {
        self.mode = mode
        self.completion = completion
    }

    public func present() {
        for screen in NSScreen.screens {
            let panel = OverlayPanel(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false,
                screen: screen
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.isReleasedWhenClosed = false
            let view = OverlayView(frame: NSRect(origin: .zero, size: screen.frame.size), screen: screen, mode: mode)
            view.onFinish = { [weak self] result in self?.finish(result) }
            panel.contentView = view
            panel.initialFirstResponder = view
            panels.append(panel)
        }
        NSCursor.crosshair.push()
        NSApp.activate(ignoringOtherApps: true)
        for panel in panels {
            panel.orderFrontRegardless()
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(panel.contentView)
        }
    }

    private func finish(_ result: Result) {
        guard !finished else { return }
        finished = true
        NSCursor.pop()
        for panel in panels {
            panel.orderOut(nil)
        }
        panels.removeAll()
        completion(result)
    }
}

/// A panel that can become key, so the overlay receives the Escape key.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class OverlayView: NSView {
    var onFinish: ((SelectionOverlay.Result) -> Void)?

    private let screen: NSScreen
    private let mode: SelectionOverlay.Mode
    private var cursor: CGPoint?
    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var hoveredWindow: WindowCandidate?

    init(frame: NSRect, screen: NSScreen, mode: SelectionOverlay.Mode) {
        self.screen = screen
        self.mode = mode
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("OverlayView is created in code only")
    }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        cursor = point
        if case .window(let windows) = mode {
            hoveredWindow = WindowPicker.window(at: globalTopLeft(for: point), in: windows)
        }
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        dragStart = point
        dragCurrent = point
        cursor = point
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        cursor = dragCurrent
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        switch mode {
        case .region:
            guard let start = dragStart else { return }
            let rect = CaptureGeometry.rect(from: start, to: point)
            if CaptureGeometry.isLargeEnough(rect) {
                onFinish?(.region(screen: screen, rect: rect))
            } else {
                dragStart = nil
                dragCurrent = nil
                needsDisplay = true
            }
        case .window:
            if let hoveredWindow {
                onFinish?(.window(hoveredWindow))
            }
        case .color:
            onFinish?(.color(screen: screen, point: point))
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onFinish?(.cancelled)
        } else {
            super.keyDown(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.25).setFill()
        bounds.fill()

        if let selection = currentSelection() {
            NSGraphicsContext.current?.cgContext.setBlendMode(.clear)
            selection.fill()
            NSGraphicsContext.current?.cgContext.setBlendMode(.normal)
            NSColor.white.setStroke()
            let outline = NSBezierPath(rect: selection)
            outline.lineWidth = 1
            outline.stroke()
            drawSizeLabel(for: selection)
        }

        if case .window = mode, let hoveredWindow {
            let frame = localRect(for: hoveredWindow)
            NSGraphicsContext.current?.cgContext.setBlendMode(.clear)
            frame.fill()
            NSGraphicsContext.current?.cgContext.setBlendMode(.normal)
            NSColor.systemBlue.setStroke()
            let outline = NSBezierPath(rect: frame)
            outline.lineWidth = 2
            outline.stroke()
        }

        if let cursor, ScreenshotSettings.crosshairEnabled() {
            drawGuides(through: cursor)
        }
    }

    private func drawGuides(through point: CGPoint) {
        let guides = CaptureGeometry.guideLines(through: point, in: bounds)
        let path = NSBezierPath()
        path.move(to: guides.horizontal.from)
        path.line(to: guides.horizontal.to)
        path.move(to: guides.vertical.from)
        path.line(to: guides.vertical.to)
        path.lineWidth = 0.5
        NSColor.white.withAlphaComponent(0.8).setStroke()
        path.stroke()
    }

    private func drawSizeLabel(for rect: NSRect) {
        let text = "\(Int(rect.width)) × \(Int(rect.height))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let size = text.size(withAttributes: attributes)
        let origin = NSPoint(x: rect.minX, y: rect.maxY + 4)
        let background = NSRect(x: origin.x, y: origin.y, width: size.width + 8, height: size.height + 4)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: background, xRadius: 4, yRadius: 4).fill()
        text.draw(at: NSPoint(x: origin.x + 4, y: origin.y + 2), withAttributes: attributes)
    }

    private func currentSelection() -> NSRect? {
        guard case .region = mode else { return nil }
        guard let start = dragStart, let current = dragCurrent else { return nil }
        return CaptureGeometry.rect(from: start, to: current)
    }

    /// The window frame converted into this view's coordinates.
    private func localRect(for window: WindowCandidate) -> NSRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let appKit = CaptureGeometry.appKitRect(fromTopLeftGlobal: window.frame, primaryScreenHeight: primaryHeight)
        return appKit.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
    }

    /// A view point in the global top-left coordinate space used by window
    /// bounds.
    private func globalTopLeft(for point: CGPoint) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let appKitX = point.x + screen.frame.minX
        let appKitY = point.y + screen.frame.minY
        return CGPoint(x: appKitX, y: primaryHeight - appKitY)
    }
}
