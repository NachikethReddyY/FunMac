import Foundation

/// Keeps what hangs on the line between launches and rebuilds. The file lives in
/// Application Support, which a rebuild does not touch, so the line comes back as
/// it was. Every change rewrites it, so an archived or trashed card is gone from it
/// and never comes back.
public enum LineStore {
    struct Record: Codable, Equatable {
        let id: UUID
        let path: String
        let hungAt: Date
    }

    public static func defaultURL() -> URL {
        let support = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )) ?? FileManager.default.homeDirectoryForCurrentUser
        return support.appendingPathComponent("FunMac/clothesline.json")
    }

    public static func save(_ entries: [LineQueue.Entry], to url: URL) throws {
        let records = entries.map { Record(id: $0.id, path: $0.url.path, hungAt: $0.hungAt) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(records).write(to: url, options: .atomic)
    }

    /// The saved entries, oldest first. Entries whose file no longer exists are left out.
    public static func load(from url: URL, fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> [LineQueue.Entry] {
        guard let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return [] }
        return records
            .map { LineQueue.Entry(id: $0.id, url: URL(fileURLWithPath: $0.path).standardizedFileURL, hungAt: $0.hungAt) }
            .filter { fileExists($0.url) }
            .sorted { $0.hungAt < $1.hungAt }
    }
}
