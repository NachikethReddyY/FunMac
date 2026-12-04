import CoreServices
import Foundation

/// What one FSEvents callback reported.
public struct FolderEvents: Sendable, Equatable {
    /// Files that were created, modified or moved in just now.
    public var files: [String] = []
    /// The same, replayed from before the stream started. Only when started from a stored event id.
    public var history: [String] = []
    /// Folders whose events were lost, so their contents must be looked at.
    public var rescan: [String] = []
    /// The stream's newest event id: start from here next time to miss nothing after this batch.
    public var latestEventID: UInt64 = 0
}

/// One FSEvents stream for one folder. Reports files created, modified or moved in, including ones this
/// app writes itself (its own screenshots). Without a stored event id it starts from "now", so files
/// that already exist are never reported.
public final class FolderWatcher: @unchecked Sendable {
    public typealias Handler = @Sendable (FolderEvents) -> Void

    private let folder: String
    private let sinceEventID: UInt64?
    private let handler: Handler
    private let queue = DispatchQueue(label: "com.funmac.optimiser.fsevents", qos: .utility)
    private var stream: FSEventStreamRef?
    /// Touched only on `queue` once the stream has started.
    private var isReplayingHistory = false

    public init(folder: String, since sinceEventID: UInt64? = nil, handler: @escaping Handler) {
        self.folder = folder
        self.sinceEventID = sinceEventID
        self.handler = handler
    }

    /// The id to resume from: the stored one, unless it is missing or newer than any the system has given
    /// out (the event database was reset).
    static func resumeID(stored: UInt64?, current: UInt64) -> UInt64? {
        guard let stored, stored > 0, stored <= current else { return nil }
        return stored
    }

    public func start() {
        guard stream == nil else { return }
        let paths = [folder] as CFArray
        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let flags = UInt32(
            kFSEventStreamCreateFlagFileEvents
                | kFSEventStreamCreateFlagNoDefer
                | kFSEventStreamCreateFlagUseCFTypes
        )
        let resume = Self.resumeID(stored: sinceEventID, current: FSEventsGetCurrentEventId())
        isReplayingHistory = resume != nil
        guard let stream = FSEventStreamCreate(
            nil,
            { streamRef, info, count, rawPaths, eventFlags, _ in
                guard let info else { return }
                let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
                let cfPaths = unsafeBitCast(rawPaths, to: CFArray.self)
                var events = FolderEvents()
                for index in 0..<count {
                    let flag = Int(eventFlags[index])
                    if flag & kFSEventStreamEventFlagHistoryDone != 0 {
                        watcher.isReplayingHistory = false
                        continue
                    }
                    guard let raw = CFArrayGetValueAtIndex(cfPaths, index) else { continue }
                    let path = unsafeBitCast(raw, to: CFString.self) as String
                    if flag & kFSEventStreamEventFlagMustScanSubDirs != 0 {
                        events.rescan.append(path)
                        continue
                    }
                    // Only file-level events, and only ones that mean content arrived or changed.
                    let interesting = flag & kFSEventStreamEventFlagItemIsFile != 0
                        && flag & (kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemRenamed) != 0
                        && flag & kFSEventStreamEventFlagItemRemoved == 0
                    guard interesting else { continue }
                    if watcher.isReplayingHistory {
                        events.history.append(path)
                    } else {
                        events.files.append(path)
                    }
                }
                events.latestEventID = FSEventStreamGetLatestEventId(streamRef)
                if !events.files.isEmpty || !events.history.isEmpty || !events.rescan.isEmpty {
                    watcher.handler(events)
                }
            },
            &context,
            paths,
            resume ?? FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.3,
            flags
        ) else { return }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    public func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    deinit { stop() }
}
