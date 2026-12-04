import AppKit
import ImageIO

/// Pictures for the popup: thumbnails decoded off the main thread, and app and
/// file icons. Cached for as long as the app runs.
@MainActor
enum ClipboardImages {
    static let rowPixels = 64
    static let previewPixels = 1600

    private static let thumbnails = NSCache<NSString, NSImage>()
    private static let appIcons = NSCache<NSString, NSImage>()

    static func cachedThumbnail(fileName: String, maxPixels: Int) -> NSImage? {
        thumbnails.object(forKey: key(fileName, maxPixels))
    }

    /// Nil when the file is missing or is not an image.
    static func thumbnail(fileName: String, in store: ClipboardImageStore, maxPixels: Int) async -> NSImage? {
        if let cached = cachedThumbnail(fileName: fileName, maxPixels: maxPixels) { return cached }
        let url = store.url(forFileName: fileName)
        let decoded = await Task.detached(priority: .userInitiated) {
            decode(url, maxPixels: maxPixels)
        }.value
        guard let decoded else { return nil }
        let image = NSImage(cgImage: decoded, size: NSSize(width: decoded.width, height: decoded.height))
        thumbnails.setObject(image, forKey: key(fileName, maxPixels))
        return image
    }

    static func appIcon(bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = appIcons.object(forKey: bundleID as NSString) { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        appIcons.setObject(icon, forKey: bundleID as NSString)
        return icon
    }

    private static func key(_ fileName: String, _ maxPixels: Int) -> NSString {
        "\(maxPixels)/\(fileName)" as NSString
    }

    private nonisolated static func decode(_ url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
