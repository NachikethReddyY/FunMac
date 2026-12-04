import AppKit
import ImageIO
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// The desktop picture, for the wallpaper backdrop.
enum DesktopWallpaper {
    @MainActor
    static func url(for screen: NSScreen?) -> URL? {
        guard let screen = screen ?? NSScreen.main else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)
    }

    /// The first frame of the file, no larger than a big display. Nil when it cannot be read,
    /// as when the desktop rotates through a folder. Reads the file: call it off the main thread.
    static func load(_ url: URL?) -> CGImage? {
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 6144,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

/// The picture "Edit Styles…" shows when there is no screenshot to try styles on.
enum StyleSample {
    /// The most recently changed image in `folder`. Reads the folder: call it off the main thread.
    static func latestImage(in folder: URL) -> CGImage? {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        )) ?? []
        let newest = files
            .filter { ImageFormat.forExtension($0.pathExtension) != nil }
            .map { ($0, (try? $0.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast) }
            .max { $0.1 < $1.1 }
        return newest.flatMap { StyleCommand.loadImage($0.0) }
    }

    /// A plain drawn window of content.
    static func placeholder() -> CGImage? {
        let width = 1200
        let height = 800
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.setFillColor(CGColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(srgbRed: 0.36, green: 0.45, blue: 0.95, alpha: 1))
        context.fill(CGRect(x: 80, y: 640, width: 460, height: 56))
        context.setFillColor(CGColor(srgbRed: 0.8, green: 0.81, blue: 0.85, alpha: 1))
        for row in 0..<6 {
            context.fill(CGRect(x: 80, y: 540 - row * 80, width: row % 2 == 0 ? 1040 : 820, height: 28))
        }
        return context.makeImage()
    }
}

/// What the style editor is working on. Rendering happens off the main thread.
@MainActor
@Observable
final class StyleEditorModel {
    enum SizeChoice: Hashable {
        case original
        case width
        case longEdge
        case multiple(Int)
    }

    let images: [CGImage]
    let captureScale: CGFloat
    let store: StyleStore

    /// The style being edited. It reaches the store only through Done or Save as New Style.
    var draft: ShotStyle {
        didSet {
            guard draft != oldValue else { return }
            remember(draft.backdrop)
            if draft.backdrop == .wallpaper { loadWallpaper() }
            schedulePreview()
        }
    }
    private(set) var selectedID: UUID
    /// Edits to styles that were switched away from.
    @ObservationIgnored private var drafts: [UUID: ShotStyle] = [:]

    /// The last colors used, so switching the kind of background and back keeps them.
    private(set) var lastColor = RGBA.white
    private(set) var lastStops: [RGBA]
    private(set) var lastAngle: Double

    var isCustomCanvas: Bool
    private(set) var preview: CGImage?
    /// A preview has taken long enough to say so.
    private(set) var isSlow = false
    private(set) var renderFailed = false
    private(set) var wallpaperFailed = false
    private(set) var isExporting = false
    var status: String?

    @ObservationIgnored private var screen: NSScreen?
    @ObservationIgnored private var wallpaper: CGImage?
    @ObservationIgnored private var wallpaperURL: URL?
    @ObservationIgnored private var wallpaperTask: Task<Void, Never>?
    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var exportTask: Task<Void, Never>?
    /// The screenshots shrunk for the last preview, kept while the factor holds.
    @ObservationIgnored private var shrunk: (factor: CGFloat, images: [CGImage])?

    init(images: [CGImage], store: StyleStore, screen: NSScreen?) {
        self.images = images
        self.store = store
        self.screen = screen
        captureScale = screen?.backingScaleFactor ?? 2
        let style = store.autoStyle ?? store.styles.first ?? ShotStyle.builtIns[0]
        draft = style
        selectedID = style.id
        isCustomCanvas = !Self.isPreset(style.canvas)
        if case .gradient(let stops, let angle) = Backdrop.defaultGradient {
            lastStops = stops
            lastAngle = angle
        } else {
            lastStops = [.white, .black]
            lastAngle = 135
        }
        if case .scale(let factor) = store.exportOptions.size,
           ExportMultiple.multiple(for: factor, captureScale: captureScale) == nil {
            store.exportOptions.size = .original
        }
        remember(style.backdrop)
        if style.backdrop == .wallpaper { loadWallpaper() }
        schedulePreview()
    }

    // MARK: Styles

    static func isBuiltIn(_ id: UUID) -> Bool {
        ShotStyle.builtIns.contains { $0.id == id }
    }

    private static func isPreset(_ canvas: CanvasSize) -> Bool {
        CanvasSize.presets.contains { $0.size == canvas }
    }

    private func stored(_ id: UUID) -> ShotStyle? {
        store.styles.first { $0.id == id }
    }

    var isBuiltInSelected: Bool { Self.isBuiltIn(selectedID) }

    /// A built-in that was changed: it is kept only if saved as a new style.
    var isUnsaved: Bool { isBuiltInSelected && draft != stored(selectedID) }

    var usesAutomatically: Bool {
        get { !isUnsaved && store.autoStyle?.id == selectedID }
        set { store.setAutoStyle(newValue ? selectedID : nil) }
    }

    func select(_ id: UUID) {
        guard id != selectedID, let style = stored(id) else { return }
        drafts[selectedID] = draft
        show(drafts[id] ?? style)
    }

    private func show(_ style: ShotStyle) {
        selectedID = style.id
        isCustomCanvas = !Self.isPreset(style.canvas)
        draft = style
    }

    func saveAsNew(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var copy = draft
        copy.id = UUID()
        copy.name = trimmed
        // The edits move to the new style; the one they came from stays as saved.
        drafts[selectedID] = nil
        show(store.add(copy))
    }

    func rename(to name: String) {
        guard !isBuiltInSelected else { return }
        store.rename(selectedID, to: name)
        if let renamed = stored(selectedID) { draft.name = renamed.name }
    }

    func delete() {
        guard !isBuiltInSelected else { return }
        store.remove(selectedID)
        drafts[selectedID] = nil
        let next = store.styles.first ?? ShotStyle.builtIns[0]
        show(drafts[next.id] ?? next)
    }

    /// Keeps the edits made to saved styles. Built-ins never change.
    func commit() {
        drafts[selectedID] = draft
        for (id, edited) in drafts where !Self.isBuiltIn(id) {
            if let saved = stored(id), saved != edited { store.update(edited) }
        }
    }

    private func remember(_ backdrop: Backdrop) {
        switch backdrop {
        case .solid(let color):
            lastColor = color
        case .gradient(let stops, let angle):
            lastStops = stops
            lastAngle = angle
        case .none, .wallpaper, .blurred:
            break
        }
    }

    // MARK: Export size

    var sizeChoice: SizeChoice {
        get {
            switch store.exportOptions.size {
            case .original: .original
            case .width: .width
            case .longEdge: .longEdge
            case .scale(let factor): ExportMultiple.multiple(for: factor, captureScale: captureScale).map(SizeChoice.multiple) ?? .original
            }
        }
        set {
            store.exportOptions.size = switch newValue {
            case .original: .original
            case .width: .width(1600)
            case .longEdge: .longEdge(2048)
            case .multiple(let multiple): .scale(ExportMultiple.factor(multiple, captureScale: captureScale))
            }
        }
    }

    // MARK: Wallpaper and preview

    /// The window moved to another screen, which may have another desktop picture.
    func moved(to screen: NSScreen?) {
        self.screen = screen
        if draft.backdrop == .wallpaper { loadWallpaper() }
    }

    private func loadWallpaper() {
        let url = DesktopWallpaper.url(for: screen)
        if url == wallpaperURL, wallpaper != nil || wallpaperFailed || wallpaperTask != nil { return }
        wallpaperURL = url
        wallpaper = nil
        wallpaperFailed = false
        wallpaperTask?.cancel()
        wallpaperTask = Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) { DesktopWallpaper.load(url) }.value
            guard let self, !Task.isCancelled else { return }
            wallpaper = image
            wallpaperFailed = image == nil
            wallpaperTask = nil
            schedulePreview()
        }
    }

    private func schedulePreview() {
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard let self, !Task.isCancelled else { return }
            let style = draft
            let factor = StylePreview.factor(
                for: images.map { CGSize(width: $0.width, height: $0.height) }, style: style, scale: captureScale
            )
            let cached = shrunk?.factor == factor ? shrunk?.images : nil
            let (images, wallpaper, scale) = (images, wallpaper, captureScale)
            let slow = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled { self?.isSlow = true }
            }
            let job = Task.detached(priority: .userInitiated) { () -> ([CGImage], CGImage?) in
                let inputs = cached ?? (factor < 1 ? images.map { ShotExport.resized($0, to: .scale(Double(factor))) } : images)
                if Task.isCancelled { return (inputs, nil) }
                let output = ShotComposer.render(
                    inputs, style: StylePreview.style(style, shrunkBy: factor), wallpaper: wallpaper, scale: scale * factor
                )
                return (inputs, output)
            }
            let (inputs, output) = await withTaskCancellationHandler {
                await job.value
            } onCancel: {
                job.cancel()
                slow.cancel()
            }
            slow.cancel()
            guard !Task.isCancelled else { return }
            shrunk = (factor, inputs)
            preview = output
            renderFailed = output == nil
            isSlow = false
        }
    }

    // MARK: Export

    /// The styled image at full size. The export size is not applied yet.
    private func renderFull() async -> CGImage? {
        await wallpaperTask?.value
        let (images, style, wallpaper, scale) = (images, draft, wallpaper, captureScale)
        return await Task.detached(priority: .userInitiated) {
            ShotComposer.render(images, style: style, wallpaper: wallpaper, scale: scale)
        }.value
    }

    func copy() {
        let size = store.exportOptions.size
        export("Copying…") { model in
            guard let full = await model.renderFull() else { return "Could not render the picture" }
            let (image, png) = await Task.detached(priority: .userInitiated) {
                let image = ShotExport.resized(full, to: size)
                return (image, ImageEncoder.encode(image, as: .png))
            }.value
            guard !Task.isCancelled else { return nil }
            guard let png else { return "Could not copy the picture" }
            ScreenshotOutput.copyImage(png: png, image: image)
            return "Copied"
        }
    }

    func save(attachedTo window: NSWindow?) {
        guard !isExporting, let window else { return }
        let options = store.exportOptions
        let panel = NSSavePanel()
        panel.allowedContentTypes = [options.format == .png ? .png : .jpeg]
        panel.canCreateDirectories = true
        panel.directoryURL = ScreenshotSettings.saveFolder()
        panel.nameFieldStringValue = ScreenshotNaming.fileName(
            date: Date(), appName: nil, summary: "Styled", fileExtension: ShotExport.fileExtension(options)
        )
        panel.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard response == .OK, let url = panel.url else { return }
                self?.write(to: url, options: options)
            }
        }
    }

    private func write(to url: URL, options: ExportOptions) {
        export("Saving…") { model in
            guard let full = await model.renderFull() else { return "Could not render the picture" }
            let data = await Task.detached(priority: .userInitiated) { ShotExport.data(full, options: options) }.value
            guard !Task.isCancelled else { return nil }
            guard let data else { return "Could not encode the picture" }
            do {
                try data.write(to: url, options: .atomic)
                try? ScreenshotOutput.tagAsScreenCapture(url)
                return "Saved \(url.lastPathComponent)"
            } catch {
                return "Could not save: \(error.localizedDescription)"
            }
        }
    }

    /// Runs one export at a time. `work` returns the line to show when it is over.
    private func export(_ message: String, _ work: @escaping @MainActor (StyleEditorModel) async -> String?) {
        guard !isExporting else { return }
        isExporting = true
        status = message
        exportTask = Task { [weak self] in
            guard let self else { return }
            let result = await work(self)
            isExporting = false
            status = result
        }
    }

    /// The window closed: nothing still rendering is of use.
    func cancel() {
        previewTask?.cancel()
        wallpaperTask?.cancel()
        exportTask?.cancel()
    }
}

/// Hosts the style editor in a resizable window.
@MainActor
final class StyleEditorController: NSObject, NSWindowDelegate {
    /// The most screenshots combined into one picture.
    static let maxImages = 12

    private var panel: NSPanel?
    private var model: StyleEditorModel?

    func show(images: [CGImage], store: StyleStore) {
        guard !images.isEmpty else { return }
        close()
        let model = StyleEditorModel(images: images, store: store, screen: NSScreen.main)
        let view = StyleEditorView(
            model: model,
            save: { [weak self] in model.save(attachedTo: self?.panel) },
            done: { [weak self] in
                model.commit()
                self?.close()
            }
        )
        let host = NSHostingController(rootView: view)
        host.sceneBridgingOptions = [.toolbars]
        let panel = NSPanel(contentViewController: host)
        panel.styleMask = [.titled, .closable, .resizable]
        panel.title = images.count > 1 ? "Style \(images.count) Screenshots" : "Style Screenshot"
        panel.toolbarStyle = .unified
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.contentMinSize = NSSize(width: 860, height: 560)
        panel.setContentSize(NSSize(width: 1040, height: 680))
        panel.center()
        panel.delegate = self
        self.panel = panel
        self.model = model
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        model?.cancel()
        model = nil
        panel?.delegate = nil
        panel?.orderOut(nil)
        panel = nil
    }

    func windowWillClose(_ notification: Notification) {
        close()
    }

    func windowDidChangeScreen(_ notification: Notification) {
        model?.moved(to: panel?.screen)
    }
}
