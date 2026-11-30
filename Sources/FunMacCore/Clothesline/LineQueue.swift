import CoreGraphics
import Foundation

/// What hangs on the line, oldest first. Pure value logic: the line only
/// decides what is shown; the files themselves never move.
public struct LineQueue: Equatable, Sendable {
    public struct Entry: Equatable, Identifiable, Sendable {
        public let id: UUID
        public let url: URL
        public let hungAt: Date
    }

    public private(set) var entries: [Entry] = []
    public private(set) var capacity: Int

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    /// A line that already holds `entries`, oldest first, as saved from an earlier run.
    public init(capacity: Int, entries: [Entry]) {
        self.capacity = max(1, capacity)
        self.entries = entries
        _ = trimToCapacity()
    }

    /// Hangs `url` at the newest end. A file already on the line is not hung
    /// twice. When the line is full, the oldest entries fall off and are returned.
    @discardableResult
    public mutating func hang(_ url: URL, at date: Date = Date()) -> (hung: Entry?, fell: [Entry]) {
        let standard = url.standardizedFileURL
        guard !entries.contains(where: { $0.url.standardizedFileURL == standard }) else {
            return (nil, [])
        }
        let entry = Entry(id: UUID(), url: standard, hungAt: date)
        entries.append(entry)
        return (entry, trimToCapacity())
    }

    /// Takes one entry down. Returns it, or nil when it was not on the line.
    @discardableResult
    public mutating func takeDown(_ id: UUID) -> Entry? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        return entries.remove(at: index)
    }

    /// Points an entry at a file it was renamed to. Its place and id stay the same.
    @discardableResult
    public mutating func replaceURL(from old: URL, to new: URL) -> Bool {
        let standard = old.standardizedFileURL
        guard let index = entries.firstIndex(where: { $0.url == standard }) else { return false }
        let entry = entries[index]
        entries[index] = Entry(id: entry.id, url: new.standardizedFileURL, hungAt: entry.hungAt)
        return true
    }

    /// Changes how many entries fit, for example after the screen changes.
    @discardableResult
    public mutating func setCapacity(_ newCapacity: Int) -> [Entry] {
        capacity = max(1, newCapacity)
        return trimToCapacity()
    }

    private mutating func trimToCapacity() -> [Entry] {
        let overflow = entries.count - capacity
        guard overflow > 0 else { return [] }
        let fell = Array(entries.prefix(overflow))
        entries.removeFirst(overflow)
        return fell
    }

    /// How many cards fit across a line of `width` points.
    public static func capacity(forWidth width: CGFloat, cardWidth: CGFloat, spacing: CGFloat, margin: CGFloat) -> Int {
        let usable = width - 2 * margin
        guard usable > cardWidth else { return 1 }
        return Int((usable + spacing) / (cardWidth + spacing))
    }
}
