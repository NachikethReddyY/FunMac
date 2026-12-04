import CoreServices
import Foundation

/// One FSEvents stream for one folder. Reports paths of files created, modified or moved in.
/// Starts from "now", so files that already exist are never reported (no backlog flood).
/// Uses `kFSEventStreamCreateFlagIgnoreSelf`, so writes made by this process do not come back.
public final class FolderWatcher: @unchecked Sendable {
    public typealias Handler = @Sendable ([String]) -> Void

    private let folder: String
    private let handler: Handler
    private let queue = DispatchQueue(label: "com.funmac.optimiser.fsevents", qos: .utility)
    private var stream: FSEventStreamRef?

    public init(folder: String, handler: @escaping Handler) {
        self.folder = folder
        self.handler = handler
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
                | kFSEventStreamCreateFlagIgnoreSelf
                | kFSEventStreamCreateFlagUseCFTypes
        )
        guard let stream = FSEventStreamCreate(
            nil,
            { _, info, count, rawPaths, eventFlags, _ in
                guard let info else { return }
                let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
                let cfPaths = unsafeBitCast(rawPaths, to: CFArray.self)
                var files: [String] = []
                for index in 0..<count {
                    let flag = eventFlags[index]
                    // Only file-level events, and only ones that mean content arrived or changed.
                    let interesting = flag & UInt32(kFSEventStreamEventFlagItemIsFile) != 0
                        && flag & UInt32(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemRenamed) != 0
                        && flag & UInt32(kFSEventStreamEventFlagItemRemoved) == 0
                    if interesting, let path = CFArrayGetValueAtIndex(cfPaths, index) {
                        files.append(unsafeBitCast(path, to: CFString.self) as String)
                    }
                }
                if !files.isEmpty { watcher.handler(files) }
            },
            &context,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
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
