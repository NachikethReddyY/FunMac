import Foundation

@MainActor
public final class EmojiFrequencyStore {
    public static let defaultsKey = "funmac.emoji.usage"
    private struct Entry: Codable, Sendable { var count: Int; var lastUsed: Date }
    private let defaults: UserDefaults
    private let now: () -> Date
    private var entries: [String: Entry]

    public init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        if let data = defaults.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) {
            entries = decoded
        } else {
            entries = [:]
        }
    }

    public func recordUse(of character: String) {
        var entry = entries[character] ?? Entry(count: 0, lastUsed: now())
        entry.count += 1
        entry.lastUsed = now()
        entries[character] = entry
        trim()
        save()
    }

    public func frequent(limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        return entries.keys.sorted {
            let lhs = score(entries[$0]!), rhs = score(entries[$1]!)
            return lhs == rhs ? $0 < $1 : lhs > rhs
        }.prefix(limit).map { $0 }
    }

    public var scores: [String: Double] { entries.mapValues(score) }

    public func remove(_ character: String) {
        entries.removeValue(forKey: character)
        save()
    }

    public func clear() {
        entries.removeAll()
        save()
    }

    private func score(_ entry: Entry) -> Double {
        let days = max(0, now().timeIntervalSince(entry.lastUsed) / 86_400)
        return Double(entry.count) * pow(0.5, days / 14)
    }

    private func trim() {
        guard entries.count > 200 else { return }
        let removeCount = entries.count - 200
        for key in entries.keys.sorted(by: { score(entries[$0]!) < score(entries[$1]!) }).prefix(removeCount) {
            entries.removeValue(forKey: key)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
