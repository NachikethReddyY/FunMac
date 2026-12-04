import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

struct WallpaperImage: Identifiable, Sendable {
    let url: URL
    let name: String
    let isImported: Bool

    var id: String { url.path }

    static func thumbnail(at url: URL, maxSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize,
        ] as CFDictionary)
    }
}

enum WallpaperLayout: String, CaseIterable {
    case fill = "Fill"
    case fit = "Fit"
    case span = "Span"
}

enum WallpaperLibrary {
    enum LibraryError: LocalizedError {
        case unreadableImage
        case renderFailed
        case displaysChanged

        var errorDescription: String? {
            switch self {
            case .unreadableImage: "This file could not be read as an image."
            case .renderFailed: "Ultra Mac could not prepare the wallpaper for your displays."
            case .displaysChanged: "The display layout changed. Apply the wallpaper again."
            }
        }
    }

    static func systemImages() -> [WallpaperImage] {
        let folders = [
            URL(fileURLWithPath: "/System/Library/Desktop Pictures", isDirectory: true),
            URL(fileURLWithPath: "/Library/Desktop Pictures", isDirectory: true),
        ]
        return folders.flatMap { folder in
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles
            )) ?? []
        }.compactMap { url in
            guard isImageFile(url) else { return nil }
            return WallpaperImage(url: url, name: url.deletingPathExtension().lastPathComponent, isImported: false)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func copyImage(from source: URL, into folder: URL) throws -> WallpaperImage {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }

        guard isImageFile(source), WallpaperImage.thumbnail(at: source, maxSize: 64) != nil else {
            throw LibraryError.unreadableImage
        }
        let directory = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let destination = directory.appendingPathComponent(source.lastPathComponent)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        return WallpaperImage(url: destination, name: source.deletingPathExtension().lastPathComponent, isImported: true)
    }

    static func renderSpan(image: URL, displays: [DisplayGeometry], into folder: URL) throws -> [URL] {
        let desktop = displays.reduce(CGRect.null) { $0.union($1.frame) }
        let largestScale = displays.map(\.scale).max() ?? 1
        let attributes = try image.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let version = "\(image.path)\n\(attributes.contentModificationDate ?? .distantPast)\n\(attributes.fileSize ?? 0)"
        let key = SHA256.hash(data: Data("\(version)\n\(displays)".utf8)).map { String(format: "%02x", $0) }.joined()
        let directory = folder.appendingPathComponent(key, isDirectory: true)
        let destinations = displays.indices.map { directory.appendingPathComponent("\($0).jpg") }
        if destinations.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) { return destinations }

        let maxSize = Int(min(8192, ceil(max(desktop.width, desktop.height) * largestScale)))
        guard let source = WallpaperImage.thumbnail(at: image, maxSize: maxSize) else {
            throw LibraryError.unreadableImage
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (display, destination) in zip(displays, destinations) {
            try Task.checkCancellation()
            let width = Int((display.frame.width * display.scale).rounded())
            let height = Int((display.frame.height * display.scale).rounded())
            guard let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { throw LibraryError.renderFailed }

            let crop = spanImageFrame(imageSize: CGSize(width: source.width, height: source.height),
                                      desktop: desktop, display: display.frame)
            context.setFillColor(CGColor.black)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            context.scaleBy(x: display.scale, y: display.scale)
            context.draw(source, in: crop)
            guard let rendered = context.makeImage() else { throw LibraryError.renderFailed }

            let buffer = NSMutableData()
            guard let encoder = CGImageDestinationCreateWithData(buffer, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw LibraryError.renderFailed
            }
            CGImageDestinationAddImage(encoder, rendered, [
                kCGImageDestinationLossyCompressionQuality: 0.92,
            ] as CFDictionary)
            guard CGImageDestinationFinalize(encoder) else { throw LibraryError.renderFailed }
            try buffer.write(to: destination, options: .atomic)
        }
        return destinations
    }

    /// Fill the combined desktop once, then express the same image in each display's coordinates.
    static func spanImageFrame(imageSize: CGSize, desktop: CGRect, display: CGRect) -> CGRect {
        let scale = max(desktop.width / imageSize.width, desktop.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: desktop.midX - size.width / 2 - display.minX,
                      y: desktop.midY - size.height / 2 - display.minY, width: size.width, height: size.height)
    }

    private static func isImageFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentTypeKey]),
              values.isRegularFile == true else { return false }
        return values.contentType?.conforms(to: .image) == true
    }
}
