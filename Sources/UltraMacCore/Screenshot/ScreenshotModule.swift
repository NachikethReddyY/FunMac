import AppKit
import Carbon
import CoreGraphics
import SwiftUI

/// Screenshots: region, window, full screen, scrolling capture and color
/// picking. Every capture is copied, saved to ~/Pictures/Ultra Mac, added to the
/// clipboard history, and opened in the editor.
///
/// Shortcuts use Control+Option+Shift so they stay clear of the system's
/// Command+Shift shortcuts and of the Hyper Key combination.
@MainActor
public final class ScreenshotModule: FunModule {
    public static let moduleID = "screenshot"

    public let id = ScreenshotModule.moduleID
    public let name = "Screenshots"
    public let symbol = "camera.viewfinder"
    public let summary = "Capture regions, windows, full screens or scrolling areas, with annotation, text recognition and color picking."
    public let category: ModuleCategory = .fun
    public let enabledByDefault = true

    private static let modifiers = UInt32(controlKey | optionKey | shiftKey)

    public var actions: [FunAction] {
        [
            action("screenshot.region", "Capture Region", keyCode: 21) { [weak self] _ in
                self?.startOverlay(.region, purpose: .capture)
            },
            action("screenshot.fullscreen", "Capture Full Screen", keyCode: 20) { [weak self] _ in
                self?.captureFullScreen()
            },
            action("screenshot.window", "Capture Window", keyCode: 23) { [weak self] _ in
                self?.startWindowCapture()
            },
            action("screenshot.color", "Pick Color", keyCode: 22) { [weak self] _ in
                self?.startOverlay(.color, purpose: .color)
            },
            action("screenshot.scroll", "Capture Scrolling Area", keyCode: 26) { [weak self] _ in
                self?.startOverlay(.region, purpose: .scroll)
            },
            action("screenshot.cutout", "Capture a Cut-out", keyCode: 28) { [weak self] _ in
                self?.startOverlay(.region, purpose: .cutOut)
            },
            FunAction(
                id: "screenshot.line",
                title: "Show or Hide the Line",
                symbol: "party.popper",
                defaultShortcut: KeyCombo(keyCode: 9, modifiers: UInt32(controlKey | optionKey))
            ) { [weak self] _ in
                self?.line.toggle()
            },
        ]
    }

    /// The clothesline: captures hang on it as they are taken.
    private let line = ClotheslineController()

    private let history: ClipboardStore?
    private let pins = PinnedShotController()
    private let editor = CaptureEditorController()
    private var overlay: SelectionOverlay?

    private enum Purpose {
        case capture
        case scroll
        case cutOut
        case color
    }

    private var purpose: Purpose = .capture
    /// The app the user was in when a capture started, used in the file name.
    private var sourceAppName: String?

    /// - Parameter history: when set, each capture also goes into clipboard history.
    public init(history: ClipboardStore? = nil) {
        self.history = history
        line.onOpenInEditor = { [weak self] url in self?.openInEditor(url) }
    }

    public func start(context: ActionContext) {
        line.start()
        // `FUNMAC_BENCHMARK=1` times the pipeline at launch, writes the report, and quits.
        if let mode = ProcessInfo.processInfo.environment["FUNMAC_BENCHMARK"] {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                let gaps = mode == "series" ? ScreenshotBenchmark.seriesGaps : [0, 0, 0]
                _ = await ScreenshotBenchmark.run(gaps: gaps)
                NSApp.terminate(nil)
            }
        }
    }



    public var settingsView: AnyView? {
        AnyView(VStack(alignment: .leading, spacing: 18) {
            ScreenshotSettingsView(onFolderChange: { [weak self] in self?.line.restartWatcher() })
            ClotheslineSettingsView()
        })
    }

    public func stop() {
        overlay = nil
        editor.close()
        line.stop()
    }

    private func action(
        _ id: String,
        _ title: String,
        keyCode: UInt32,
        run: @escaping @MainActor (ActionContext) -> Void
    ) -> FunAction {
        FunAction(
            id: id,
            title: title,
            symbol: symbol,
            defaultShortcut: KeyCombo(keyCode: keyCode, modifiers: Self.modifiers),
            run: run
        )
    }

    // MARK: flows

    /// A capture is starting. The line comes down, and the on-device model loads
    /// while the user picks what to capture, so it is ready for the title.
    private func warmUpNaming() {
        line.dismissForCapture()
    }

    /// Loads the on-device title model. Runs once the user has picked what to capture, so the model
    /// loads alongside the capture and encode instead of competing with the selection overlay.
    private func prewarmNamingIfEnabled() {
        if ScreenshotSettings.aiNamingEnabled() { LocalSummarizer.prewarm() }
    }

    private func startOverlay(_ mode: SelectionOverlay.Mode, purpose: Purpose) {
        guard overlay == nil, ensurePermission() else { return }
        warmUpNaming()
        self.purpose = purpose
        sourceAppName = NSWorkspace.shared.frontmostApplication?.localizedName
        let overlay = SelectionOverlay(mode: mode) { [weak self] result in
            self?.overlay = nil
            self?.handle(result)
        }
        self.overlay = overlay
        overlay.present()
    }

    private func startWindowCapture() {
        guard ensurePermission() else { return }
        sourceAppName = NSWorkspace.shared.frontmostApplication?.localizedName
        startOverlay(.window(ScreenCapturer.onScreenWindows()), purpose: .capture)
    }

    private func captureFullScreen() {
        guard ensurePermission(), let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        sourceAppName = NSWorkspace.shared.frontmostApplication?.localizedName
        warmUpNaming()
        prewarmNamingIfEnabled()
        capture(.fullScreen, origin: screen.frame) { try await ScreenCapturer.captureFullScreen(screen) }
    }

    private func handle(_ result: SelectionOverlay.Result) {
        if case .cancelled = result { return }
        prewarmNamingIfEnabled()
        switch result {
        case .cancelled:
            return
        case .region(let screen, let rect):
            let global = rect.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
            switch purpose {
            case .scroll:
                capture(.scroll, origin: global) { try await ScrollCapture.capture(region: rect, on: screen) }
            case .cutOut:
                capture(.cutOut, origin: global) { try await ScreenCapturer.captureRegion(rect, on: screen) }
            default:
                capture(.region, origin: global) { try await ScreenCapturer.captureRegion(rect, on: screen) }
            }
        case .window(let window):
            sourceAppName = window.ownerName
            let primary = NSScreen.screens.first?.frame.height ?? 0
            let origin = CaptureGeometry.appKitRect(fromTopLeftGlobal: window.frame, primaryScreenHeight: primary)
            capture(.window, origin: origin) { try await ScreenCapturer.captureWindow(id: window.id) }
        case .color(let screen, let point):
            pickColor(at: point, on: screen)
        }
    }

    /// Runs a capture after the overlay has left the screen, then delivers it.
    /// `origin` is where it was taken, in AppKit screen coordinates, so the card
    /// can fly from there.
    private func capture(_ kind: CaptureKind, origin: CGRect?, _ make: @escaping @MainActor () async throws -> CGImage) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            do {
                var image = try await make()
                if kind == .cutOut {
                    // No subject found: keep the picture as it is rather than losing it.
                    image = (try? BackgroundRemover.cutOut(image)) ?? image
                }
                deliver(image, kind: kind, origin: origin)
            } catch {
                report(error)
            }
        }
    }

    private func pickColor(at point: CGPoint, on screen: NSScreen) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            do {
                let color = try await ScreenCapturer.color(at: point, on: screen)
                ScreenshotOutput.copyText(color.hex)
                NSSound(named: "Tink")?.play()
            } catch {
                report(error)
            }
        }
    }

    private func deliver(_ image: CGImage, kind: CaptureKind, origin: CGRect?) {
        guard let png = ScreenshotOutput.pngData(for: image) else {
            report(ScreenCapturer.CaptureError.pixelReadFailed)
            return
        }
        ScreenshotOutput.copyImage(png: png, image: image)
        if ScreenshotSettings.aiNamingEnabled(), LocalModelStatus.current == .available {
            let format = ScreenshotSettings.format(for: kind)
            let pending = ScreenshotSettings.saveFolder()
                .appendingPathComponent(".UltraMac-pending-\(UUID().uuidString).\(format.fileExtension)")
            // The card hangs at once, from the image in memory. The file is written and named after.
            line.hangCapture(pending, image: image, from: origin)
            nameInBackground(pending: pending, image: image, appName: sourceAppName, fileExtension: format.fileExtension, format: format)
        } else if let saved = try? ScreenshotOutput.saveImage(image, kind: kind, appName: sourceAppName) {
            line.hang(saved, from: origin)
        }
        if let history {
            try? ScreenshotOutput.addToHistory(png: png, image: image, store: history)
        }
        if ScreenshotSettings.opensEditor() {
            presentEditor(image: image, kind: kind)
        }
    }

    /// Opens the editor on `image`. Its buttons work on the image as it is annotated.
    /// `sourceURL` is the screenshot's file when it came from the line: Done then
    /// saves the marked-up picture back to that file, and the card shows it.
    private func presentEditor(image: CGImage, kind: CaptureKind, sourceURL: URL? = nil) {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        editor.show(image: image, actions: EditorActions(
            copy: { rendered in
                if let data = ScreenshotOutput.pngData(for: rendered) {
                    ScreenshotOutput.copyImage(png: data, image: rendered)
                }
            },
            save: { rendered in
                _ = try? ScreenshotOutput.saveImage(rendered, kind: kind)
            },
            pin: { [pins] rendered in
                pins.pin(rendered, backingScale: scale)
            },
            copyText: { [weak self] rendered in
                self?.copyRecognizedText(from: rendered)
            },
            close: { [weak self] in
                self?.editor.close()
            },
            done: { [weak self] rendered, changed in
                guard changed, let sourceURL else { return }
                self?.saveEdits(rendered, to: sourceURL)
            }
        ))
    }

    /// Writes the marked-up picture over the file it came from, in the same format.
    private func saveEdits(_ image: CGImage, to url: URL) {
        guard let format = ImageFormat.forExtension(url.pathExtension),
              let data = ImageEncoder.encode(image, as: format) else { return }
        do {
            try data.write(to: url, options: .atomic)
            try ScreenshotOutput.tagAsScreenCapture(url)
            line.refreshed(url)
        } catch {
            report(error)
        }
    }

    /// Opens a screenshot from the line in the editor.
    private func openInEditor(_ url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            report(ScreenCapturer.CaptureError.pixelReadFailed)
            return
        }
        presentEditor(image: image, kind: .region, sourceURL: url)
    }

    /// Saves the capture at once under a temporary, hidden name, so it hangs on
    /// the line straight away. The title is worked out in the background, then
    /// the file takes its real name and the card follows it.
    private func nameInBackground(pending: URL, image: CGImage, appName: String?, fileExtension: String, format: ImageFormat) {
        Task { @MainActor in
            if let data = ImageEncoder.encode(image, as: format) {
                try? FileManager.default.createDirectory(at: pending.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: pending, options: .atomic)
                try? ScreenshotOutput.tagAsScreenCapture(pending)
            }
            let lines = (try? await TextRecognizer.lines(in: image)) ?? []
            let text = lines.map(\.text).joined(separator: "\n")
            // The on-device model; a failure only leaves the title out.
            let summary = try? await LocalSummarizer.summarize(text)
            let searchable = [summary ?? "", String(text.prefix(600))].joined(separator: "\n")
            let name = ScreenshotNaming.fileName(
                date: Date(), appName: appName, summary: summary, fileExtension: fileExtension
            )
            let folder = ScreenshotSettings.saveFolder()
            let final = KeepsakeBox.uniqueDestination(for: name, in: folder)
            do {
                try FileManager.default.moveItem(at: pending, to: final)
                line.renamed(from: pending, to: final)
                if !searchable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    try? ScreenshotOutput.tagSearchable(final, description: searchable)
                }
                line.log("named: \(final.lastPathComponent)")
            } catch {
                // The file keeps its temporary name, which is still a valid screenshot.
            }
        }
    }

    private func copyRecognizedText(from image: CGImage) {
        Task { @MainActor in
            do {
                let lines = try await TextRecognizer.lines(in: image)
                let text = lines.map(\.text).joined(separator: "\n")
                if text.isEmpty {
                    showMessage("No text was found in the screenshot.")
                } else {
                    ScreenshotOutput.copyText(text)
                }
            } catch {
                report(error)
            }
        }
    }

    // MARK: permission and errors

    private func ensurePermission() -> Bool {
        if ScreenCapturer.hasPermission { return true }
        ScreenCapturer.requestPermission()
        showMessage(
            "Allow Ultra Mac in System Settings → Privacy & Security → Screen Recording, then try again. "
                + "macOS may ask you to restart Ultra Mac after you allow it."
        )
        return false
    }

    private func report(_ error: Error) {
        showMessage(error.localizedDescription)
    }

    private func showMessage(_ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Screenshot"
        alert.informativeText = message
        alert.runModal()
    }
}
