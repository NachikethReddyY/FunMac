import AppKit

/// The real pasteboard behind `PasteboardReading`.
@MainActor
public final class SystemPasteboard: PasteboardReading {
    private let pasteboard: NSPasteboard

    public init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    public var changeCount: Int { pasteboard.changeCount }

    public var types: [String] {
        (pasteboard.types ?? []).map(\.rawValue)
    }

    public var sourceAppBundleID: String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    public var sourceAppName: String? {
        NSWorkspace.shared.frontmostApplication?.localizedName
    }

    public func string(forType type: String) -> String? {
        pasteboard.string(forType: NSPasteboard.PasteboardType(type))
    }

    public func data(forType type: String) -> Data? {
        pasteboard.data(forType: NSPasteboard.PasteboardType(type))
    }

    public func fileURLs() -> [URL] {
        let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        return objects ?? []
    }

    /// PNG data is used as-is. TIFF (what many apps put on the pasteboard) is
    /// converted to PNG. Returns nil when there is no image or it cannot be read.
    public func pastedImage() -> PastedImage? {
        if let png = pasteboard.data(forType: .png), let rep = NSBitmapImageRep(data: png) {
            return PastedImage(png: png, width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return PastedImage(png: png, width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return nil
    }
}
