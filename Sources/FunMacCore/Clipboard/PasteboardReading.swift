import Foundation

/// Pasteboard type identifiers the clipboard history reads.
public enum PasteboardType {
    public static let string = "public.utf8-plain-text"
    public static let rtf = "public.rtf"
    public static let png = "public.png"
    public static let tiff = "public.tiff"
    public static let fileURL = "public.file-url"
}

/// An image already converted to PNG, with its pixel size.
public struct PastedImage: Equatable, Sendable {
    public let png: Data
    public let width: Int
    public let height: Int

    public init(png: Data, width: Int, height: Int) {
        self.png = png
        self.width = width
        self.height = height
    }
}

/// What the watcher needs from the pasteboard. `SystemPasteboard` is the real
/// adapter; tests use a fake.
@MainActor
public protocol PasteboardReading: AnyObject {
    /// Increases whenever the pasteboard's contents change.
    var changeCount: Int { get }
    /// Every type identifier currently on the pasteboard.
    var types: [String] { get }
    /// The app that most likely made the copy (the frontmost app when polled).
    var sourceAppBundleID: String? { get }
    var sourceAppName: String? { get }

    func string(forType type: String) -> String?
    func data(forType type: String) -> Data?
    func fileURLs() -> [URL]
    /// The image on the pasteboard as PNG, if there is one.
    func pastedImage() -> PastedImage?
}
