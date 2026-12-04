import Foundation

/// Decides when a file has stopped changing, so a half-written download is not read.
/// Feed it the file's size and modification date each time you look. It reports `true`
/// once both have stayed the same for `quietPeriod`. Pure value type, so it is testable with a fake clock.
public struct SettleGate: Sendable {
    public let quietPeriod: TimeInterval
    private var lastSize: Int64?
    private var lastModified: Date?
    private var stableSince: Date?

    public init(quietPeriod: TimeInterval = 1.0) {
        self.quietPeriod = quietPeriod
    }

    public mutating func observe(size: Int64, modified: Date, now: Date) -> Bool {
        if size != lastSize || modified != lastModified {
            lastSize = size
            lastModified = modified
            stableSince = now
            return false
        }
        let since = stableSince ?? now
        stableSince = since
        return now.timeIntervalSince(since) >= quietPeriod
    }
}
