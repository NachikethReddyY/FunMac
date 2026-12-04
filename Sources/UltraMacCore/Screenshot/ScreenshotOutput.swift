import AppKit
import CoreGraphics
import Darwin

/// Where a finished screenshot goes: the pasteboard, a PNG file, and the
/// clipboard history.
@MainActor
public enum ScreenshotOutput {
    /// The extended attribute macOS sets on every screenshot it saves. Apps
    /// such as Tendedero recognise screenshots by it.
    static let screenCaptureTag = "com.apple.metadata:kMDItemIsScreenCapture"

    /// Where macOS saves screenshots: the `location-screenshot` preference (or
    /// the older `location`) when that folder exists, otherwise the Desktop.
    /// Saving here, and tagging the file, puts Ultra Mac captures wherever macOS
    /// screenshots go, so every watcher sees them as normal screenshots.
    public static var defaultDirectory: URL {
        let domain = "com.apple.screencapture" as CFString
        let raw = (CFPreferencesCopyAppValue("location-screenshot" as CFString, domain) as? String)
            ?? (CFPreferencesCopyAppValue("location" as CFString, domain) as? String)
        return screenshotFolder(preferred: raw, exists: { path in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        })
    }

    /// Pure choice of the screenshot folder, so it can be tested. An empty or
    /// missing preference, or a folder that does not exist, falls back to the Desktop.
    public static func screenshotFolder(preferred: String?, exists: (String) -> Bool) -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let preferred, !preferred.isEmpty {
            let path = (preferred as NSString).expandingTildeInPath
            if exists(path) {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return home.appendingPathComponent("Desktop", isDirectory: true)
    }

    /// Marks a file the way macOS marks its own screenshots: a binary `true`
    /// plist in the `kMDItemIsScreenCapture` extended attribute.
    public static func tagAsScreenCapture(_ url: URL) throws {
        let value = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
        let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return value.withUnsafeBytes { buffer in
                setxattr(path, screenCaptureTag, buffer.baseAddress, buffer.count, 0, 0)
            }
        }
        if result != 0 {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    static let descriptionAttribute = "com.apple.metadata:kMDItemDescription"

    /// Writes the picture's summary and recognized text into its Spotlight description,
    /// so searching Spotlight or Finder finds a screenshot by what it shows.
    public static func tagSearchable(_ url: URL, description: String) throws {
        let trimmed = String(description.prefix(1000))
        let value = try PropertyListSerialization.data(fromPropertyList: trimmed, format: .binary, options: 0)
        let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return value.withUnsafeBytes { buffer in
                setxattr(path, descriptionAttribute, buffer.baseAddress, buffer.count, 0, 0)
            }
        }
        if result != 0 { throw CocoaError(.fileWriteUnknown) }
    }

    /// The Spotlight description a file carries, if any.
    public static func searchableDescription(_ url: URL) -> String? {
        url.withUnsafeFileSystemRepresentation { path -> String? in
            guard let path else { return nil }
            let size = getxattr(path, descriptionAttribute, nil, 0, 0, 0)
            guard size > 0 else { return nil }
            var buffer = Data(count: size)
            let read = buffer.withUnsafeMutableBytes { getxattr(path, descriptionAttribute, $0.baseAddress, size, 0, 0) }
            guard read == size,
                  let text = try? PropertyListSerialization.propertyList(from: buffer, format: nil) as? String else { return nil }
            return text
        }
    }

    public static func isTaggedAsScreenCapture(_ url: URL) -> Bool {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return getxattr(path, screenCaptureTag, nil, 0, 0, 0) >= 0
        }
    }

    /// `Ultra Mac Screenshot 2026-11-30 at 14.05.09.png`, in local time.
    public static func fileName(for date: Date, fileExtension: String = "png", timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Ultra Mac Screenshot \(formatter.string(from: date)).\(fileExtension)"
    }

    /// Saves a capture in the format chosen for its kind, in the chosen folder,
    /// tagged as a screenshot. Returns the file's URL.
    public static func saveImage(_ image: CGImage, kind: CaptureKind, date: Date = Date(), appName: String? = nil) throws -> URL {
        let format = ScreenshotSettings.format(for: kind)
        guard let data = ImageEncoder.encode(image, as: format) else { throw CocoaError(.fileWriteUnknown) }
        let directory = ScreenshotSettings.saveFolder()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Same pattern as the titled names: yyyyMMdd_App_Summary, with "Screenshot" as the summary.
        let name = ScreenshotNaming.fileName(
            date: date, appName: appName, summary: nil, fileExtension: format.fileExtension
        )
        let url = directory.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        try tagAsScreenCapture(url)
        return url
    }

    public static func pngData(for image: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// Puts the image on the pasteboard as PNG and TIFF, so both image-aware
    /// and older apps can paste it.
    public static func copyImage(png: Data, image: CGImage) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(cgImage: image).tiffRepresentation {
            pasteboard.setData(tiff, forType: .tiff)
        }
    }

    public static func copyText(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Writes the PNG into `directory` (macOS's screenshot folder by default),
    /// tags it as a screenshot, and returns the file URL.
    public static func save(png: Data, to directory: URL = defaultDirectory, date: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(fileName(for: date))
        try png.write(to: url, options: .atomic)
        try tagAsScreenCapture(url)
        return url
    }

    /// Adds the PNG to the clipboard history, so recent screenshots show up there too.
    public static func addToHistory(png: Data, image: CGImage, store: ClipboardStore, date: Date = Date()) throws {
        let fileName = try store.images.writePNG(png)
        let item = ClipboardItem(
            payload: .image(fileName: fileName, width: image.width, height: image.height),
            sourceAppBundleID: Bundle.main.bundleIdentifier,
            sourceAppName: "Ultra Mac Screenshot",
            createdAt: date,
            lastUsedAt: date
        )
        try store.add(item, now: date)
    }
}
