import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The kinds of capture, each with its own saved format.
public enum CaptureKind: String, CaseIterable, Sendable {
    case region
    case window
    case fullScreen
    case scroll
    case cutOut

    public var title: String {
        switch self {
        case .region: "Region"
        case .window: "Window"
        case .fullScreen: "Full screen"
        case .scroll: "Scrolling area"
        case .cutOut: "Cut-out (no background)"
        }
    }
}

/// A file format a screenshot can be saved as.
public enum ImageFormat: String, CaseIterable, Sendable {
    case png
    case jpeg
    case heic
    case tiff

    public var title: String {
        switch self {
        case .png: "PNG (lossless)"
        case .jpeg: "JPEG (small, lossy)"
        case .heic: "HEIC (small, Apple)"
        case .tiff: "TIFF (uncompressed)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        case .tiff: "tiff"
        }
    }

    /// The format for a file extension, if it is one Ultra Mac writes.
    public static func forExtension(_ fileExtension: String) -> ImageFormat? {
        switch fileExtension.lowercased() {
        case "png": .png
        case "jpg", "jpeg": .jpeg
        case "heic": .heic
        case "tif", "tiff": .tiff
        default: nil
        }
    }

    public var type: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        }
    }

    /// JPEG and HEIC trade quality for size; the others are exact.
    public var isLossy: Bool { self == .jpeg || self == .heic }
}

/// The screenshot settings: the format of each kind of capture, and the folder
/// captures are saved to. Stored in UserDefaults, read at each capture.
@MainActor
public enum ScreenshotSettings {
    public static let saveFolderKey = "funmac.screenshot.saveFolder"

    public static func formatKey(_ kind: CaptureKind) -> String {
        "funmac.screenshot.format.\(kind.rawValue)"
    }

    public static func format(for kind: CaptureKind, defaults: UserDefaults = .standard) -> ImageFormat {
        // A cut-out has a transparent background, which only PNG keeps.
        if kind == .cutOut { return .png }
        guard let raw = defaults.string(forKey: formatKey(kind)), let format = ImageFormat(rawValue: raw) else {
            return .png
        }
        return format
    }

    public static func setFormat(_ format: ImageFormat, for kind: CaptureKind, defaults: UserDefaults = .standard) {
        defaults.set(format.rawValue, forKey: formatKey(kind))
    }

    /// The folder captures are saved to. The macOS screenshot folder unless the user chose another.
    public static func saveFolder(defaults: UserDefaults = .standard) -> URL {
        if let path = defaults.string(forKey: saveFolderKey), !path.isEmpty {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return ScreenshotOutput.defaultDirectory
    }

    public static let crosshairKey = "funmac.screenshot.crosshair"
    public static let openEditorKey = "funmac.screenshot.openEditor"

    /// Crosshair guides across the screen while selecting. Off by default.
    public static func crosshairEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: crosshairKey)
    }

    public static func setCrosshair(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: crosshairKey)
    }

    /// Whether each capture opens in the editor. Off by default: captures go to the line instead.
    public static func opensEditor(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: openEditorKey)
    }

    public static func setOpensEditor(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: openEditorKey)
    }

    public static let aiNamingKey = "funmac.screenshot.aiNaming"

    /// Whether screenshots are named from their text by the on-device model. On by default;
    /// it does nothing where the model is not available.
    public static func aiNamingEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: aiNamingKey) as? Bool ?? true
    }

    public static func setAINaming(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: aiNamingKey)
    }

    /// Chooses a folder, or nil to go back to the macOS screenshot folder.
    public static func setSaveFolder(_ folder: URL?, defaults: UserDefaults = .standard) {
        defaults.set(folder?.path, forKey: saveFolderKey)
    }
}

/// Encodes a captured image in the chosen format.
public enum ImageEncoder {
    public static func encode(_ image: CGImage, as format: ImageFormat, quality: Double = 0.92) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, format.type.identifier as CFString, 1, nil
        ) else { return nil }
        var options: [CFString: Any] = [:]
        if format.isLossy {
            options[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
