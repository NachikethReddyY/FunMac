import AppKit
import ApplicationServices

@MainActor
protocol GIFPasting: AnyObject {
    /// Pastes into the frontmost app, then puts the clipboard back.
    func paste(_ gif: Data, named: String) async -> GIFPasteOutcome
    func copy(_ gif: Data, named: String)
    func copyLink(_ url: URL)
}

enum GIFPasteOutcome: Equatable {
    case pasted
    /// Left on the clipboard for the person to paste.
    case copiedOnly
    case refused(String)
}

/// Puts a GIF on the pasteboard as its bytes and as a temporary file, so both
/// kinds of app keep the animation. No still image or text type is offered,
/// which an app might prefer over the GIF.
@MainActor
final class SystemGIFPaster: GIFPasting {
    static let gifType = "com.compuserve.gif"
    private static let maxNameCharacters = 60
    /// File systems limit names by bytes, which a few long emoji can reach.
    private static let maxNameBytes = 200

    private typealias Snapshot = [[(NSPasteboard.PasteboardType, Data)]]

    private let pasteboard: NSPasteboard
    private let directory: URL
    private let trusted: () -> Bool
    private let requestTrust: () -> Void
    private let pressPaste: () -> Void
    private let restoreDelay: Duration

    /// The clipboard to put back, and the change count of the paste that
    /// replaced it.
    private var owed: (original: Snapshot, changeCount: Int)?
    private(set) var pendingRestore: Task<Void, Never>?

    init(
        pasteboard: NSPasteboard = .general,
        directory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("UltraMacGIF", isDirectory: true),
        trusted: @escaping () -> Bool = { AXIsProcessTrusted() },
        requestTrust: @escaping () -> Void = ClipboardPaster.systemRequestTrust,
        pressPaste: @escaping () -> Void = { SystemGIFPaster.pressCommandV() },
        restoreDelay: Duration = .milliseconds(1500)
    ) {
        self.pasteboard = pasteboard
        self.directory = directory
        self.trusted = trusted
        self.requestTrust = requestTrust
        self.pressPaste = pressPaste
        self.restoreDelay = restoreDelay
    }

    func paste(_ gif: Data, named title: String) async -> GIFPasteOutcome {
        guard Self.isGIF(gif) else { return .refused("That file is not a GIF.") }
        guard let file = writeFile(gif, named: title) else { return .refused("The GIF could not be saved.") }

        guard trusted() else {
            forgetRestore()
            write(Self.representations(gif: gif, fileURL: file, transient: false))
            requestTrust()
            return .copiedOnly
        }

        // If the last paste's GIF is still there, the clipboard to put back is
        // the one from before it, not that GIF.
        let original: Snapshot
        if let owed, owed.changeCount == pasteboard.changeCount {
            original = owed.original
        } else {
            original = snapshot()
        }
        forgetRestore()
        guard write(Self.representations(gif: gif, fileURL: file, transient: true)) else {
            restore(original)
            return .refused("The clipboard did not take the GIF.")
        }
        let ours = pasteboard.changeCount
        owed = (original, ours)
        pressPaste()

        let delay = restoreDelay
        pendingRestore = Task {
            // A newer paste or copy cancels this one.
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            owed = nil
            // Never overwrite something copied in the meantime.
            guard pasteboard.changeCount == ours else { return }
            restore(original)
        }
        return .pasted
    }

    func copy(_ gif: Data, named title: String) {
        guard Self.isGIF(gif) else { return }
        let file = writeFile(gif, named: title)
        forgetRestore()
        write(Self.representations(gif: gif, fileURL: file, transient: false))
    }

    func copyLink(_ url: URL) {
        forgetRestore()
        pasteboard.clearContents()
        pasteboard.setString(url.absoluteString, forType: .string)
    }

    func clearTemporaryFiles() {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: directory.path)) ?? [] {
            try? files.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    static func isGIF(_ data: Data) -> Bool {
        let header = data.prefix(6)
        return header.elementsEqual("GIF87a".utf8) || header.elementsEqual("GIF89a".utf8)
    }

    /// A safe file name made from a GIF's title.
    static func fileName(for title: String) -> String {
        let suffix = ".gif"
        let cleaned = String(String.UnicodeScalarView(title.unicodeScalars.map { scalar in
            let unsafe = scalar == "/" || scalar == ":"
                || scalar.properties.generalCategory == .control
                // Direction overrides can disguise a name's ending.
                || scalar.properties.isBidiControl
            return unsafe ? " " : scalar
        }))
        var stem = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if stem.lowercased().hasSuffix(suffix) { stem.removeLast(suffix.count) }
        stem = String(stem.drop { $0 == "." || $0.isWhitespace })
        stem = String(stem.prefix(maxNameCharacters - suffix.count))
        while stem.utf8.count > maxNameBytes - suffix.count { stem.removeLast() }
        stem = stem.trimmingCharacters(in: .whitespaces)
        return (stem.isEmpty ? "GIF" : stem) + suffix
    }

    /// What goes on the pasteboard, one entry per type. A transient write is
    /// one that clipboard managers should not keep.
    static func representations(gif: Data, fileURL: URL?, transient: Bool) -> [(type: String, data: Data)] {
        var result: [(type: String, data: Data)] = [(gifType, gif)]
        if let fileURL {
            result.append((PasteboardType.fileURL, Data(fileURL.absoluteString.utf8)))
        }
        if transient {
            result.append((ClipboardPolicy.transientType, Data()))
        }
        result.append((ClipboardPolicy.ownWriteType, Data()))
        return result
    }

    /// Replaces any earlier temporary file with this GIF.
    private func writeFile(_ gif: Data, named title: String) -> URL? {
        clearTemporaryFiles()
        let url = directory.appendingPathComponent(Self.fileName(for: title), isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try gif.write(to: url, options: .atomic)
        } catch {
            return nil
        }
        return url
    }

    @discardableResult
    private func write(_ representations: [(type: String, data: Data)]) -> Bool {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        for representation in representations {
            item.setData(representation.data, forType: .init(representation.type))
        }
        return pasteboard.writeObjects([item])
    }

    private func forgetRestore() {
        pendingRestore?.cancel()
        pendingRestore = nil
        owed = nil
    }

    private func snapshot() -> Snapshot {
        (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
    }

    private func restore(_ saved: Snapshot) {
        pasteboard.clearContents()
        let items = saved.map { representations in
            let item = NSPasteboardItem()
            for (type, data) in representations { item.setData(data, forType: type) }
            // Putting it back is not a new copy.
            item.setData(Data(), forType: .init(ClipboardPolicy.ownWriteType))
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }

    /// ⌘V. A private event source keeps keys still held out of the shortcut.
    private static func pressCommandV() {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: ClipboardPaster.commandVKeyCode, keyDown: down)
            event?.flags = .maskCommand
            event?.setIntegerValueField(.eventSourceUserData, value: SyntheticEvent.marker)
            event?.post(tap: .cghidEventTap)
        }
    }
}
