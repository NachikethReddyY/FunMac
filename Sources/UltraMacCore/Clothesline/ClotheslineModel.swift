import AppKit
import SwiftUI

/// The line's state for the views: what hangs, its thumbnails, which cards are
/// still flying in, and the breeze.
@MainActor
final class ClotheslineModel: ObservableObject {
    @Published private(set) var queue: LineQueue
    @Published private(set) var thumbnails: [UUID: NSImage] = [:]
    /// Cards still in flight. They stay hidden until they land.
    @Published private(set) var flying: Set<UUID> = []
    /// Cards pushed off a full line. They fade out, then are removed.
    @Published private(set) var leaving: [LineQueue.Entry] = []
    /// Goes up by one each time the line comes down, so the cards sway.
    @Published private(set) var gust = 0
    /// Cards being dragged right now. They fade while the piles are open.
    @Published private(set) var dragging: Set<UUID> = []

    /// Called after every change to what hangs, so it can be saved.
    var onChange: (() -> Void)?

    init(capacity: Int = 8) {
        queue = LineQueue(capacity: capacity)
    }

    /// Puts back what was on the line in an earlier run, with each picture reloaded.
    func restore(_ entries: [LineQueue.Entry]) {
        queue = LineQueue(capacity: queue.capacity, entries: entries)
        thumbnails = [:]
        for entry in queue.entries {
            thumbnails[entry.id] = ClotheslineThumbnail.make(entry.url)
        }
    }

    var entries: [LineQueue.Entry] { queue.entries }

    /// Every card on the line as drawn, left to right: those fading out first, then the rest.
    var displayed: [LineQueue.Entry] { leaving + queue.entries }

    /// Moves cards off the line: they fade for a moment, then are gone.
    private func fade(_ fallen: [LineQueue.Entry]) {
        guard !fallen.isEmpty else { return }
        leaving.append(contentsOf: fallen)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(480))
            guard let self else { return }
            for entry in fallen {
                self.leaving.removeAll { $0.id == entry.id }
                self.thumbnails[entry.id] = nil
                self.flying.remove(entry.id)
            }
        }
    }

    /// Hangs `url` and returns its entry, or nil when it is already on the line
    /// or cannot be read as an image.
    @discardableResult
    func hang(_ url: URL) -> LineQueue.Entry? {
        let standard = url.standardizedFileURL
        guard !queue.entries.contains(where: { $0.url == standard }),
              let thumb = ClotheslineThumbnail.make(standard) else { return nil }
        return hang(standard, thumbnail: thumb)
    }

    /// Hangs `url` with a thumbnail already made, without reading the file. The
    /// file may still be on its way to disk.
    @discardableResult
    func hang(_ url: URL, thumbnail thumb: NSImage) -> LineQueue.Entry? {
        let standard = url.standardizedFileURL
        guard !queue.entries.contains(where: { $0.url == standard }) else { return nil }
        let result = queue.hang(standard)
        guard let entry = result.hung else { return nil }
        thumbnails[entry.id] = thumb
        fade(result.fell)
        onChange?()
        return entry
    }

    /// Redraws a card's picture from its file, after the file changed on disk.
    func reloadThumbnail(_ url: URL) {
        let standard = url.standardizedFileURL
        guard let entry = queue.entries.first(where: { $0.url == standard }),
              let thumb = ClotheslineThumbnail.make(standard) else { return }
        thumbnails[entry.id] = thumb
    }

    /// A card's file was renamed: the card follows it, and its picture stays.
    @discardableResult
    func renamed(from old: URL, to new: URL) -> Bool {
        defer { onChange?() }
        return queue.replaceURL(from: old, to: new)
    }

    func markFlying(_ id: UUID) {
        flying.insert(id)
    }

    func landed(_ id: UUID) {
        flying.remove(id)
    }

    func markDragging(_ id: UUID) {
        dragging.insert(id)
    }

    func endDragging() {
        dragging.removeAll()
    }

    func breeze() {
        gust += 1
    }

    func takeDown(_ id: UUID) {
        queue.takeDown(id)
        thumbnails[id] = nil
        flying.remove(id)
        onChange?()
    }

    func setCapacity(_ capacity: Int) {
        let fell = queue.setCapacity(capacity)
        fade(fell)
        if !fell.isEmpty { onChange?() }
    }

    /// Copies the card's picture to the pasteboard: the file's own PNG bytes
    /// when it is a PNG, otherwise the thumbnail.
    func copy(_ id: UUID) {
        guard let entry = queue.entries.first(where: { $0.id == id }) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if let data = try? Data(contentsOf: entry.url), let rep = NSBitmapImageRep(data: data),
           let png = rep.representation(using: .png, properties: [:]) {
            pasteboard.setData(png, forType: .png)
        } else if let image = thumbnails[id] {
            pasteboard.writeObjects([image])
        }
    }
}

/// A thumbnail of a screenshot, sized for a card. ImageIO reads only what it
/// needs, so the line keeps small images in memory.
enum ClotheslineThumbnail {
    /// A thumbnail of an image already in memory, scaled down to fit `maxPixels`.
    static func make(cgImage: CGImage, maxPixels: Int = 320) -> NSImage? {
        let largest = max(cgImage.width, cgImage.height)
        guard largest > 0 else { return nil }
        let scale = min(1, CGFloat(maxPixels) / CGFloat(largest))
        let width = max(1, Int(CGFloat(cgImage.width) * scale))
        let height = max(1, Int(CGFloat(cgImage.height) * scale))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { return nil }
        return NSImage(cgImage: scaled, size: NSSize(width: width, height: height))
    }

    static func make(_ url: URL, maxPixels: Int = 320) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
