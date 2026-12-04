import Foundation

/// Watches the pasteboard and turns each new copy into a `ClipboardItem`.
///
/// macOS has no notification for pasteboard changes, so this polls
/// `changeCount`. A copy is recorded only if it is new since the last poll,
/// and it is skipped when the policy says so.
@MainActor
public final class PasteboardWatcher {
    public typealias Handler = (ClipboardItem) -> Void

    private let pasteboard: PasteboardReading
    private let policy: () -> ClipboardPolicy
    private let imageStore: ClipboardImageStore
    private let now: () -> Date
    private let handler: Handler
    private var lastChangeCount = 0
    private var timer: Timer?

    public init(
        pasteboard: PasteboardReading,
        policy: @escaping () -> ClipboardPolicy,
        imageStore: ClipboardImageStore,
        now: @escaping () -> Date = { Date() },
        handler: @escaping Handler
    ) {
        self.pasteboard = pasteboard
        self.policy = policy
        self.imageStore = imageStore
        self.now = now
        self.handler = handler
    }

    public var isRunning: Bool { timer != nil }

    /// Starts polling. The current contents count as already seen, so starting
    /// the watcher never records what was copied before.
    public func start(interval: TimeInterval = 0.5) {
        stop()
        lastChangeCount = pasteboard.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// One check for a new copy. Does nothing while the watcher is stopped.
    public func poll() {
        guard isRunning else { return }
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count

        let policy = policy()
        guard !policy.shouldIgnore(
            sourceAppBundleID: pasteboard.sourceAppBundleID,
            pasteboardTypes: pasteboard.types
        ) else { return }

        guard let payload = makePayload(policy: policy) else { return }
        let timestamp = now()
        handler(ClipboardItem(
            payload: payload,
            sourceAppBundleID: pasteboard.sourceAppBundleID,
            sourceAppName: pasteboard.sourceAppName,
            createdAt: timestamp,
            lastUsedAt: timestamp
        ))
    }

    /// Picks the richest kind present: files, then image, then rich text, then
    /// plain text. Returns nil when there is nothing worth keeping.
    private func makePayload(policy: ClipboardPolicy) -> ClipboardPayload? {
        let files = pasteboard.fileURLs()
        if !files.isEmpty {
            return .files(files)
        }
        if let image = pasteboard.pastedImage() {
            guard let fileName = try? imageStore.writePNG(image.png) else { return nil }
            return .image(fileName: fileName, width: image.width, height: image.height)
        }
        let plain = pasteboard.string(forType: PasteboardType.string) ?? ""
        if let rtf = pasteboard.data(forType: PasteboardType.rtf), !plain.isEmpty {
            return .richText(rtf: rtf, plain: policy.cappedText(plain))
        }
        if !plain.isEmpty {
            return .text(policy.cappedText(plain))
        }
        return nil
    }
}
