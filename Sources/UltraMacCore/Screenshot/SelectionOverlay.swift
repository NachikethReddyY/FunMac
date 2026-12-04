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

/// The per-screen overlay. Everything on screen is drawn by Core Animation layers that are updated only
/// when the selection, the cursor or the hovered window changes. Nothing repaints the whole screen on a
/// mouse move: the dimmed backdrop is one shape with a hole cut for the selection, and the guides,
/// outline and size label are small shapes that move on their own.
final class OverlayView: NSView {
    var onFinish: ((SelectionOverlay.Result) -> Void)?

    private let screen: NSScreen
    private let mode: SelectionOverlay.Mode
    private var cursor: CGPoint?
    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var hoveredWindow: WindowCandidate?
    /// Read once per overlay, not on every redraw.
    private let showsGuides: Bool

    private let dimLayer = CAShapeLayer()
    private let selectionLayer = CAShapeLayer()
    private let windowLayer = CAShapeLayer()
    private let guideLayer = CAShapeLayer()
    private let sizeLabel = CATextLayer()

    private static let sizeFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)

    init(frame: NSRect, screen: NSScreen, mode: SelectionOverlay.Mode) {
        self.screen = screen
        self.mode = mode
        self.showsGuides = ScreenshotSettings.crosshairEnabled()
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = nil
        configureLayers(scale: screen.backingScaleFactor)
    }

    required init?(coder: NSCoder) {
        fatalError("OverlayView is created in code only")
    }

    private func configureLayers(scale: CGFloat) {
        guard let root = layer else { return }
        dimLayer.fillColor = NSColor.black.withAlphaComponent(0.25).cgColor
        dimLayer.fillRule = .evenOdd
        selectionLayer.fillColor = nil
        selectionLayer.strokeColor = NSColor.white.cgColor
        selectionLayer.lineWidth = 1
        windowLayer.fillColor = nil
        windowLayer.strokeColor = NSColor.systemBlue.cgColor
        windowLayer.lineWidth = 2
        guideLayer.fillColor = nil
        guideLayer.strokeColor = NSColor.white.withAlphaComponent(0.8).cgColor
        guideLayer.lineWidth = 0.5
        sizeLabel.font = Self.sizeFont
        sizeLabel.fontSize = 11
        sizeLabel.foregroundColor = NSColor.white.cgColor
        sizeLabel.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
        sizeLabel.cornerRadius = 4
        sizeLabel.alignmentMode = .left
        sizeLabel.isHidden = true
        for sublayer in [dimLayer, selectionLayer, windowLayer, guideLayer] as [CALayer] {
            sublayer.contentsScale = scale
            root.addSublayer(sublayer)
        }
        sizeLabel.contentsScale = scale
        root.addSublayer(sizeLabel)
        updateLayers()
    }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        ))
    }

    override func layout() {
        super.layout()
        // Keep the layers the size of the view after a resize or a change of display scale.
        updateLayers()
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        cursor = point
        if case .window(let windows) = mode {
            hoveredWindow = WindowPicker.window(at: globalTopLeft(for: point), in: windows)
        }
        updateLayers()
    }

    override func mouseExited(with event: NSEvent) {
        // The cursor moved to another screen. Its overlay now shows the guides, so this one drops them.
        cursor = nil
        updateLayers()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        dragStart = point
        dragCurrent = point
        cursor = point
        updateLayers()
    }

    override func mouseDragged(with event: NSEvent) {
        dragCurrent = convert(event.locationInWindow, from: nil)
        cursor = dragCurrent
        updateLayers()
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
                updateLayers()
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

    /// Brings every layer in line with the current selection, hovered window and cursor.
    /// Implicit animations are off, so each change lands on the next frame without easing.
    private func updateLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for shape in [dimLayer, selectionLayer, windowLayer, guideLayer] as [CALayer] {
            shape.frame = bounds
        }

        let selection = currentSelection()
        let windowFrame = windowHighlightFrame()
        let hole = selection ?? windowFrame

        let dim = CGMutablePath()
        dim.addRect(bounds)
        if let hole { dim.addRect(hole) }
        dimLayer.path = dim

        selectionLayer.path = selection.map { CGPath(rect: $0, transform: nil) }
        windowLayer.path = windowFrame.map { CGPath(rect: $0, transform: nil) }

        if showsGuides, let cursor {
            let guides = CaptureGeometry.guideLines(through: cursor, in: bounds)
            let path = CGMutablePath()
            path.move(to: guides.horizontal.from)
            path.addLine(to: guides.horizontal.to)
            path.move(to: guides.vertical.from)
            path.addLine(to: guides.vertical.to)
            guideLayer.path = path
        } else {
            guideLayer.path = nil
        }

        if let selection {
            let text = "\(Int(selection.width)) × \(Int(selection.height))"
            let size = (text as NSString).size(withAttributes: [.font: Self.sizeFont])
            sizeLabel.string = text
            sizeLabel.frame = CGRect(x: selection.minX, y: selection.maxY + 4, width: size.width + 8, height: size.height + 4)
            sizeLabel.isHidden = false
        } else {
            sizeLabel.isHidden = true
        }
    }

    private func windowHighlightFrame() -> NSRect? {
        guard case .window = mode, let hoveredWindow else { return nil }
        return localRect(for: hoveredWindow)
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
