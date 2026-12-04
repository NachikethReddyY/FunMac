import AppKit
import Metal
import ScreenCaptureKit

/// One live capture session. The panel is excluded from its own capture.
@MainActor
final class LidFoldCapture: NSObject {
    private enum CaptureError: LocalizedError {
        case displayUnavailable
        case overlayUnavailable

        var errorDescription: String? {
            switch self {
            case .displayUnavailable: "The built-in display could not be captured."
            case .overlayUnavailable: "The lid fold window could not be excluded from capture."
            }
        }
    }

    let display: DisplayGeometry
    var isFlat: Bool { motion.isFlat }

    private let panel: NSPanel
    private let layer = CAMetalLayer()
    private let renderer: LidFoldRenderer
    private let hingeTravel: Double
    private let frames = LidFoldFrames()
    private var displayLink: CADisplayLink?
    private var output: FoldStreamOutput?
    private var stream: SCStream?
    private var isStarting = false
    private var isClosed = false
    private var hasImage = false
    private var pendingFrame: CVPixelBuffer?
    private var lastTick: CFTimeInterval?
    private var renderedProgress = 0.0
    private var motion = LidFoldMotion()

    init(screen: NSScreen, display: DisplayGeometry, renderer: LidFoldRenderer, hingeTravel: Double) {
        self.display = display
        self.renderer = renderer
        self.hingeTravel = hingeTravel
        panel = NSPanel(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false, screen: screen
        )
        super.init()

        panel.setFrame(screen.frame, display: false)
        panel.title = "Ultra Mac Lid Fold"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.level = .screenSaver
        panel.isReleasedWhenClosed = false

        let bounds = CGRect(origin: .zero, size: screen.frame.size)
        let content = NSView(frame: bounds)
        layer.device = renderer.device
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.contentsScale = display.scale
        layer.drawableSize = CGSize(width: bounds.width * display.scale, height: bounds.height * display.scale)
        layer.frame = bounds
        layer.opacity = 0
        content.wantsLayer = true
        content.layer = layer
        panel.contentView = content
    }

    func start(onFailure: @escaping @MainActor @Sendable (Error) -> Void) async throws {
        panel.orderFrontRegardless()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard !isClosed, !Task.isCancelled else { return }
        guard let target = content.displays.first(where: { $0.displayID == display.id }) else {
            throw CaptureError.displayUnavailable
        }
        guard let window = content.windows.first(where: { $0.windowID == CGWindowID(panel.windowNumber) }) else {
            throw CaptureError.overlayUnavailable
        }
        let filter = SCContentFilter(display: target, excludingWindows: [window])
        filter.includeMenuBar = true

        let configuration = SCStreamConfiguration()
        let scale = min(display.scale, 2304 / max(display.frame.width, display.frame.height))
        configuration.width = Int(display.frame.width * scale) / 2 * 2
        configuration.height = Int(display.frame.height * scale) / 2 * 2
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.showsCursor = false
        configuration.queueDepth = 3

        let output = FoldStreamOutput(frames: frames) { error in
            Task { @MainActor in onFailure(error) }
        }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: output)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
        self.output = output
        self.stream = stream
        isStarting = true
        do {
            try await stream.startCapture()
        } catch {
            isStarting = false
            if isClosed { releaseStream() }
            throw error
        }
        isStarting = false
        guard !isClosed else {
            releaseStream()
            return
        }

        let link = panel.displayLink(target: self, selector: #selector(render(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        displayLink = link
        link.add(to: .main, forMode: .common)
    }

    func setTarget(_ progress: Double) { motion.record(progress, at: CACurrentMediaTime()) }

    @objc private func render(_ link: CADisplayLink) {
        if let newest = frames.take() { pendingFrame = newest }
        let elapsed = lastTick.map { link.timestamp - $0 } ?? 1.0 / 60
        lastTick = link.timestamp
        guard hasImage || pendingFrame != nil else { return }

        let progress = motion.advance(by: elapsed)
        guard pendingFrame != nil || progress != renderedProgress else { return }
        guard renderer.draw(on: layer, frame: pendingFrame, progress: progress, hingeTravel: hingeTravel) else { return }
        pendingFrame = nil
        hasImage = true
        renderedProgress = progress

        // Use a short blend near the flat position to keep projected text from ghosting.
        let blend = min(progress / 0.07, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = Float(blend * blend * (3 - 2 * blend))
        CATransaction.commit()
    }

    func stop() {
        guard !isClosed else { return }
        isClosed = true
        displayLink?.invalidate()
        displayLink = nil
        panel.orderOut(nil)
        if !isStarting { releaseStream() }
    }

    private func releaseStream() {
        guard let stream, let output else { return }
        self.stream = nil
        self.output = nil
        try? stream.removeStreamOutput(output, type: .screen)
        Task { try? await stream.stopCapture() }
    }
}

/// Retains only the newest frame, so a busy renderer cannot build up a capture backlog.
private final class LidFoldFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: CVPixelBuffer?

    func offer(_ frame: CVPixelBuffer) {
        lock.withLock { latest = frame }
    }

    func take() -> CVPixelBuffer? {
        lock.withLock {
            defer { latest = nil }
            return latest
        }
    }
}

private final class FoldStreamOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.ultramac.lid-fold.frames", qos: .userInteractive)
    private let frames: LidFoldFrames
    private let onFailure: @Sendable (Error) -> Void

    init(frames: LidFoldFrames, onFailure: @escaping @Sendable (Error) -> Void) {
        self.frames = frames
        self.onFailure = onFailure
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid, let frame = sample.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                  as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue else { return }
        frames.offer(frame)
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        onFailure(error)
    }
}
