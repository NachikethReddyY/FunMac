import AppKit
import Observation
import SwiftUI

@MainActor
public final class WallpaperModule: FunModule {
    public let id = ModuleCatalog.wallpaperID
    public let name = "Wallpaper"
    public let symbol = "photo.on.rectangle.angled"
    public var summary: String { ModuleCatalog.wallpaper.summary }
    private let model = WallpaperModel()

    public init() {}

    public var actions: [FunAction] {
        [
            FunAction(id: "wallpaper.previous", title: "Previous Wallpaper", symbol: "backward.end") { [weak self] _ in
                self?.model.stepWallpaper(by: -1)
            },
            FunAction(id: "wallpaper.next", title: "Next Wallpaper", symbol: "forward.end") { [weak self] _ in
                self?.model.stepWallpaper(by: 1)
            },
        ]
    }

    public var settingsView: AnyView? { AnyView(WallpaperSettingsView(model: model)) }

    public func start(context: ActionContext) { model.start() }
    public func stop() { model.stop() }
}

@MainActor
@Observable
final class WallpaperModel {
    private static let prefix = "funmac.wallpaper."
    private let defaults: UserDefaults
    private let storage = URL.applicationSupportDirectory
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "UltraMac", isDirectory: true)
        .appendingPathComponent("Wallpaper", isDirectory: true)

    private(set) var images: [WallpaperImage] = []
    private(set) var isEnabled = false
    private(set) var isApplying = false
    private(set) var isImporting = false
    private(set) var error: String?
    private var importTask: Task<Void, Never>?
    private var applyTask: Task<Void, Never>?
    private var rotationTask: Task<Void, Never>?

    var appliedID: String? {
        access(keyPath: \.appliedID)
        return defaults.string(forKey: Self.prefix + "applied")
    }
    var layout: WallpaperLayout {
        access(keyPath: \.layout)
        return WallpaperLayout(rawValue: defaults.string(forKey: Self.prefix + "layout") ?? "") ?? .fill
    }
    var rotationMinutes: Int {
        access(keyPath: \.rotationMinutes)
        return defaults.integer(forKey: Self.prefix + "rotateMinutes")
    }
    var shuffle: Bool {
        access(keyPath: \.shuffle)
        return defaults.bool(forKey: Self.prefix + "shuffle")
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadImages() {
        let imported = defaults.stringArray(forKey: Self.prefix + "imports") ?? []
        images = WallpaperLibrary.systemImages() + imported.compactMap { path in
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return WallpaperImage(url: url, name: url.deletingPathExtension().lastPathComponent, isImported: true)
        }
    }

    func start() {
        isEnabled = true
        loadImages()
        restartRotation()
    }

    func stop() {
        isEnabled = false
        importTask?.cancel()
        applyTask?.cancel()
        rotationTask?.cancel()
        rotationTask = nil
    }

    func setLayout(_ value: WallpaperLayout) {
        withMutation(keyPath: \.layout) { defaults.set(value.rawValue, forKey: Self.prefix + "layout") }
    }

    func setRotation(_ minutes: Int) {
        withMutation(keyPath: \.rotationMinutes) { defaults.set(minutes, forKey: Self.prefix + "rotateMinutes") }
        restartRotation()
    }

    func setShuffle(_ value: Bool) {
        withMutation(keyPath: \.shuffle) { defaults.set(value, forKey: Self.prefix + "shuffle") }
    }

    func importImages(_ result: Result<[URL], Error>) {
        guard isEnabled, !isImporting else { return }
        let sources: [URL]
        do {
            sources = try result.get()
        } catch {
            self.error = error.localizedDescription
            return
        }
        guard !sources.isEmpty else { return }

        isImporting = true
        error = nil
        let folder = storage.appendingPathComponent("Imports", isDirectory: true)
        importTask = Task {
            defer {
                isImporting = false
                importTask = nil
            }
            let worker = Task.detached(priority: .userInitiated) {
                sources.compactMap { source -> WallpaperImage? in
                    guard !Task.isCancelled else { return nil }
                    return try? WallpaperLibrary.copyImage(from: source, into: folder)
                }
            }
            let added = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard !Task.isCancelled else {
                for image in added {
                    try? FileManager.default.removeItem(at: image.url.deletingLastPathComponent())
                }
                return
            }
            let saved = defaults.stringArray(forKey: Self.prefix + "imports") ?? []
            defaults.set(saved + added.map(\.id), forKey: Self.prefix + "imports")
            loadImages()
            let failed = sources.count - added.count
            if failed > 0 { error = "Couldn’t import \(failed) of the selected images." }
        }
    }

    func stepWallpaper(by step: Int) {
        guard !images.isEmpty else { return }
        let current = images.firstIndex { $0.id == appliedID }
        let next = current.map { ($0 + step + images.count) % images.count }
            ?? (step > 0 ? 0 : images.count - 1)
        apply(images[next])
    }

    func apply(_ image: WallpaperImage) {
        guard isEnabled, !isApplying else { return }
        isApplying = true
        error = nil
        let layout = self.layout
        let screens = NSScreen.screens
        let displays = screens.compactMap(DisplayGeometry.init)
        let folder = storage.appendingPathComponent("Spans", isDirectory: true)
        applyTask = Task {
            defer {
                isApplying = false
                applyTask = nil
            }
            do {
                guard !screens.isEmpty, screens.count == displays.count else {
                    throw WallpaperLibrary.LibraryError.displaysChanged
                }
                let urls: [URL]
                if layout == .span && screens.count > 1 {
                    let worker = Task.detached(priority: .userInitiated) {
                        try WallpaperLibrary.renderSpan(image: image.url, displays: displays, into: folder)
                    }
                    urls = try await withTaskCancellationHandler {
                        try await worker.value
                    } onCancel: {
                        worker.cancel()
                    }
                } else {
                    urls = Array(repeating: image.url, count: screens.count)
                }
                try Task.checkCancellation()
                guard displays == NSScreen.screens.compactMap(DisplayGeometry.init) else {
                    throw WallpaperLibrary.LibraryError.displaysChanged
                }
                try apply(urls, layout: layout, screens: NSScreen.screens)
                withMutation(keyPath: \.appliedID) { defaults.set(image.id, forKey: Self.prefix + "applied") }
            } catch is CancellationError {
                return
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func apply(_ urls: [URL], layout: WallpaperLayout, screens: [NSScreen]) throws {
        let workspace = NSWorkspace.shared
        let previous = screens.map { (workspace.desktopImageURL(for: $0), workspace.desktopImageOptions(for: $0)) }
        let fit = layout == .fit
        let options: [NSWorkspace.DesktopImageOptionKey: Any] = [
            .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
            .allowClipping: !fit,
            .fillColor: NSColor.black,
        ]
        for (index, screen) in screens.enumerated() {
            do {
                try workspace.setDesktopImageURL(urls[index], for: screen, options: options)
            } catch {
                for restored in 0..<index {
                    let (url, options) = previous[restored]
                    if let url {
                        try? workspace.setDesktopImageURL(url, for: screens[restored], options: options ?? [:])
                    }
                }
                throw error
            }
        }
    }

    private func restartRotation() {
        rotationTask?.cancel()
        rotationTask = nil
        let minutes = rotationMinutes
        guard isEnabled, minutes > 0 else { return }
        rotationTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(Double(minutes) * 60)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                if self.shuffle {
                    if let next = self.images.filter({ $0.id != self.appliedID }).randomElement() {
                        self.apply(next)
                    }
                } else {
                    self.stepWallpaper(by: 1)
                }
            }
        }
    }
}
