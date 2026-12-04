import AppKit
import ApplicationServices

/// Puts a history item back on the pasteboard and, when allowed, presses Cmd+V
/// in the frontmost app.
///
/// Pressing keys needs Accessibility permission. Without it the item is only
/// copied, and the user pastes it themselves.
@MainActor
public final class ClipboardPaster {
    public enum PasteOutcome: Equatable {
        case pastedAutomatically
        case copiedOnly
    }

    public typealias Writer = ([(type: String, data: Data)]) -> Void
    public typealias KeyPoster = (CGKeyCode, CGEventFlags) -> Void

    static let commandVKeyCode: CGKeyCode = 9

    private let imageStore: ClipboardImageStore
    private let writer: Writer
    private let trusted: () -> Bool
    private let requestTrust: () -> Void
    private let postKey: KeyPoster

    public init(
        imageStore: ClipboardImageStore,
        writer: @escaping Writer = ClipboardPaster.systemWriter,
        trusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        requestTrust: @escaping () -> Void = ClipboardPaster.systemRequestTrust,
        postKey: @escaping KeyPoster = ClipboardPaster.postCommandV
    ) {
        self.imageStore = imageStore
        self.writer = writer
        self.trusted = trusted
        self.requestTrust = requestTrust
        self.postKey = postKey
    }

    /// Puts the item on the pasteboard. Does not press any keys.
    public func write(_ item: ClipboardItem, asPlainText: Bool = false) {
        writer(Self.representations(for: item, imageStore: imageStore, asPlainText: asPlainText))
    }

    /// Writes the item, then presses Cmd+V if Accessibility allows it.
    public func paste(
        _ item: ClipboardItem,
        asPlainText: Bool = false,
        promptForAccessibility: Bool = true
    ) -> PasteOutcome {
        write(item, asPlainText: asPlainText)
        if trusted() {
            postKey(Self.commandVKeyCode, .maskCommand)
            return .pastedAutomatically
        }
        if promptForAccessibility {
            requestTrust()
        }
        return .copiedOnly
    }

    /// What to put on the pasteboard for an item, one entry per type. Always
    /// adds the own-write marker so the watcher ignores this copy.
    ///
    /// As plain text, only the string is written: rich text loses its styling
    /// and files become their paths, one per line. Images have no text form and
    /// are written as usual.
    ///
    /// Files: only the first file is written. The pasteboard carries one item
    /// here, and multi-file paste would need one pasteboard item per file.
    static func representations(
        for item: ClipboardItem,
        imageStore: ClipboardImageStore,
        asPlainText: Bool = false
    ) -> [(type: String, data: Data)] {
        if asPlainText, let text = plainText(for: item) {
            return [(PasteboardType.string, Data(text.utf8)), (ClipboardPolicy.ownWriteType, Data())]
        }
        var result: [(type: String, data: Data)] = []
        switch item.payload {
        case .text(let text):
            result.append((PasteboardType.string, Data(text.utf8)))
        case .richText(let rtf, let plain):
            result.append((PasteboardType.rtf, rtf))
            result.append((PasteboardType.string, Data(plain.utf8)))
        case .image(let fileName, _, _):
            if let png = try? imageStore.data(forFileName: fileName) {
                result.append((PasteboardType.png, png))
            }
        case .files(let urls):
            if let first = urls.first {
                result.append((PasteboardType.fileURL, Data(first.absoluteString.utf8)))
            }
        }
        result.append((ClipboardPolicy.ownWriteType, Data()))
        return result
    }

    /// What "Paste as Plain Text" writes. Nil for an image.
    static func plainText(for item: ClipboardItem) -> String? {
        switch item.payload {
        case .text(let text), .richText(_, let text): text
        case .files(let urls): urls.map(\.path).joined(separator: "\n")
        case .image: nil
        }
    }

    public static let systemWriter: Writer = { representations in
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        for representation in representations {
            item.setData(representation.data, forType: NSPasteboard.PasteboardType(representation.type))
        }
        pasteboard.writeObjects([item])
    }

    public static let systemRequestTrust: () -> Void = {
        // Value of the AXTrustedCheckOptionPrompt constant, read as a plain string.
        let promptKey = "AXTrustedCheckOptionPrompt"
        _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
    }

    /// Posts Cmd+V to the frontmost app.
    public static let postCommandV: KeyPoster = { keyCode, flags in
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: keyDown) else {
                continue
            }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }
}
