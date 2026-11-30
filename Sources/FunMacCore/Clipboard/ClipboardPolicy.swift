import Foundation

/// Rules for what the clipboard history records and how long it keeps it.
///
/// Pure value logic, no AppKit, so every rule is unit-tested. Copies marked
/// concealed or transient (password managers) are never recorded.
public struct ClipboardPolicy: Codable, Equatable, Sendable {
    /// From nspasteboard.org: set by apps that copy secrets.
    public static let concealedType = "org.nspasteboard.ConcealedType"
    /// From nspasteboard.org: set by apps whose copies should not be kept.
    public static let transientType = "org.nspasteboard.TransientType"
    /// Written by `ClipboardPaster` so the watcher does not record its own copies.
    public static let ownWriteType = "app.funmac.clipboard.self"

    /// Maximum number of unpinned items kept. Pinned items do not count.
    public var retentionLimit: Int
    /// Unpinned items unused for longer than this are dropped. `nil` keeps them.
    public var retentionDays: Int?
    /// Text longer than this many UTF-8 bytes is cut before storage.
    public var maxTextBytes: Int
    /// Source apps whose copies are never recorded. Compared case-insensitively.
    public var ignoredBundleIDs: Set<String>
    /// Extra pasteboard types that mark a copy as not to be recorded.
    public var ignoredTypes: Set<String>

    public init(
        retentionLimit: Int = 200,
        retentionDays: Int? = 14,
        maxTextBytes: Int = 1_000_000,
        ignoredBundleIDs: Set<String> = [],
        ignoredTypes: Set<String> = []
    ) {
        self.retentionLimit = retentionLimit
        self.retentionDays = retentionDays
        self.maxTextBytes = maxTextBytes
        self.ignoredBundleIDs = ignoredBundleIDs
        self.ignoredTypes = ignoredTypes
    }

    /// True when a copy must not be recorded, based on its source app and the
    /// pasteboard types it carries.
    public func shouldIgnore(sourceAppBundleID: String?, pasteboardTypes: [String]) -> Bool {
        let types = Set(pasteboardTypes)
        if types.contains(Self.concealedType) || types.contains(Self.transientType)
            || types.contains(Self.ownWriteType) {
            return true
        }
        if !types.isDisjoint(with: ignoredTypes) {
            return true
        }
        if let bundleID = sourceAppBundleID {
            let lowered = bundleID.lowercased()
            if ignoredBundleIDs.contains(where: { $0.lowercased() == lowered }) {
                return true
            }
        }
        return false
    }

    /// `text` cut to at most `maxTextBytes` UTF-8 bytes, never splitting a
    /// character.
    public func cappedText(_ text: String) -> String {
        guard text.utf8.count > maxTextBytes else { return text }
        var result = ""
        var used = 0
        for character in text {
            let size = String(character).utf8.count
            if used + size > maxTextBytes { break }
            result.append(character)
            used += size
        }
        return result
    }

    /// The items to keep, in their original order. Pinned items are always kept.
    /// Unpinned items are dropped when older than `retentionDays` or when they
    /// fall outside the newest `retentionLimit` unpinned items.
    public func trim(_ items: [ClipboardItem], now: Date) -> [ClipboardItem] {
        let cutoff = retentionDays.map { now.addingTimeInterval(-Double($0) * 86_400) }
        let unpinned = items
            .filter { item in
                guard !item.pinned else { return false }
                guard let cutoff else { return true }
                return item.lastUsedAt >= cutoff
            }
            .sorted { $0.lastUsedAt > $1.lastUsedAt }
        let keptUnpinned = Set(unpinned.prefix(max(0, retentionLimit)).map(\.id))
        return items.filter { $0.pinned || keptUnpinned.contains($0.id) }
    }

    /// True when `item` has the same content as the most recent entry, so
    /// copying it again should bump that entry instead of adding a row.
    public func isDuplicateOfMostRecent(_ item: ClipboardItem, recent: ClipboardItem?) -> Bool {
        guard let recent else { return false }
        return recent.payload == item.payload
    }
}
