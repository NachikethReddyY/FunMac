import Foundation
import GRDB

/// Persistent clipboard history in SQLite (via GRDB). Image files live next
/// to the database and are removed once no row uses them.
public final class ClipboardStore {
    private let pool: DatabasePool
    public let images: ClipboardImageStore
    public private(set) var policy: ClipboardPolicy

    /// Opens or creates `clipboard.sqlite` and `images/` inside `directory`.
    public init(directory: URL, policy: ClipboardPolicy = ClipboardPolicy()) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        pool = try DatabasePool(path: directory.appendingPathComponent("clipboard.sqlite").path)
        images = ClipboardImageStore(directory: directory.appendingPathComponent("images", isDirectory: true))
        self.policy = policy
        try Self.migrate(pool)
    }

    private static func migrate(_ pool: DatabasePool) throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: ClipboardRow.databaseTableName) { table in
                table.primaryKey("id", .text)
                table.column("kind", .text).notNull()
                table.column("payload", .text).notNull()
                table.column("imageFileName", .text)
                table.column("searchText", .text).notNull()
                table.column("sourceAppBundleID", .text)
                table.column("sourceAppName", .text)
                table.column("createdAt", .datetime).notNull()
                table.column("lastUsedAt", .datetime).notNull()
                table.column("pinned", .boolean).notNull().defaults(to: false)
            }
            try db.create(index: "clipboard_items_lastUsedAt",
                          on: ClipboardRow.databaseTableName, columns: ["lastUsedAt"])
        }
        try migrator.migrate(pool)
    }

    /// Stores `item`. If it matches the most recent entry, that entry is bumped
    /// instead. Then the retention policy is applied.
    @discardableResult
    public func add(_ item: ClipboardItem, now: Date = Date()) throws -> ClipboardItem {
        try pool.write { db in
            let currentPolicy = policy
            if let recentRow = try ClipboardRow.order(ClipboardRow.Columns.lastUsedAt.desc).fetchOne(db),
               let recent = try? recentRow.item(),
               currentPolicy.isDuplicateOfMostRecent(item, recent: recent) {
                var bumped = recent
                bumped.lastUsedAt = item.lastUsedAt
                try ClipboardRow(bumped).update(db)
                try Self.trim(db, policy: currentPolicy, now: now, images: images)
                return bumped
            }
            try ClipboardRow(item).insert(db)
            try Self.trim(db, policy: currentPolicy, now: now, images: images)
            return item
        }
    }

    /// Items matching `query` (case-insensitive substring of content, file
    /// names and source app), pinned first, then most recently used. `kinds`
    /// limits the result to those kinds (nil means any), `pinnedOnly` to pinned
    /// items. Both apply before `limit`.
    public func items(
        matching query: String = "",
        kinds: Set<ClipboardItemKind>? = nil,
        pinnedOnly: Bool = false,
        limit: Int = 200,
        offset: Int = 0
    ) throws -> [ClipboardItem] {
        try pool.read { db in
            var request = ClipboardRow
                .order(ClipboardRow.Columns.pinned.desc, ClipboardRow.Columns.lastUsedAt.desc)
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                request = request.filter(sql: "searchText LIKE ? ESCAPE '\\'", arguments: [Self.likePattern(trimmed)])
            }
            if let kinds {
                request = request.filter(kinds.map(\.rawValue).contains(ClipboardRow.Columns.kind))
            }
            if pinnedOnly {
                request = request.filter(ClipboardRow.Columns.pinned == true)
            }
            return try request.limit(limit, offset: offset).fetchAll(db).compactMap { try? $0.item() }
        }
    }

    public func item(id: UUID) throws -> ClipboardItem? {
        try pool.read { db in
            try ClipboardRow.fetchOne(db, key: id.uuidString)?.item()
        }
    }

    public func setPinned(id: UUID, _ pinned: Bool) throws {
        try pool.write { db in
            try db.execute(
                sql: "UPDATE clipboard_items SET pinned = ? WHERE id = ?",
                arguments: [pinned, id.uuidString]
            )
        }
    }

    public func delete(id: UUID) throws {
        try pool.write { db in
            guard let row = try ClipboardRow.fetchOne(db, key: id.uuidString) else { return }
            try Self.remove([row], db: db, images: images)
        }
    }

    /// Removes unpinned items, or every item when `includePinned` is true.
    public func clear(includePinned: Bool = false) throws {
        try pool.write { db in
            let rows = includePinned
                ? try ClipboardRow.fetchAll(db)
                : try ClipboardRow.filter(ClipboardRow.Columns.pinned == false).fetchAll(db)
            try Self.remove(rows, db: db, images: images)
        }
    }

    /// Applies the current policy now (for example after the user changes it).
    public func applyPolicy(now: Date = Date()) throws {
        try pool.write { db in
            try Self.trim(db, policy: policy, now: now, images: images)
        }
    }

    public func updatePolicy(_ newPolicy: ClipboardPolicy, now: Date = Date()) throws {
        policy = newPolicy
        try applyPolicy(now: now)
    }

    public func count() throws -> Int {
        try pool.read { db in try ClipboardRow.fetchCount(db) }
    }

    // MARK: private

    /// Escapes LIKE wildcards so the user's text is matched literally.
    private static func likePattern(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
        return "%\(escaped)%"
    }

    private static func trim(_ db: Database, policy: ClipboardPolicy, now: Date, images: ClipboardImageStore) throws {
        let rows = try ClipboardRow.fetchAll(db)
        let items = try rows.map { try $0.item() }
        let kept = Set(policy.trim(items, now: now).map { $0.id.uuidString })
        let dropped = rows.filter { !kept.contains($0.id) }
        try remove(dropped, db: db, images: images)
    }

    /// Deletes the rows, then deletes any image file no remaining row uses.
    private static func remove(_ rows: [ClipboardRow], db: Database, images: ClipboardImageStore) throws {
        guard !rows.isEmpty else { return }
        try ClipboardRow.filter(keys: rows.map(\.id)).deleteAll(db)
        for fileName in Set(rows.compactMap(\.imageFileName)) {
            let stillUsed = try ClipboardRow.filter(ClipboardRow.Columns.imageFileName == fileName).fetchCount(db) > 0
            if !stillUsed {
                images.delete(fileName: fileName)
            }
        }
    }
}

/// Database form of a `ClipboardItem`. The payload is stored as JSON.
private struct ClipboardRow: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "clipboard_items"

    enum Columns {
        static let kind = Column("kind")
        static let lastUsedAt = Column("lastUsedAt")
        static let pinned = Column("pinned")
        static let imageFileName = Column("imageFileName")
    }

    var id: String
    var kind: String
    var payload: String
    var imageFileName: String?
    var searchText: String
    var sourceAppBundleID: String?
    var sourceAppName: String?
    var createdAt: Date
    var lastUsedAt: Date
    var pinned: Bool

    init(_ item: ClipboardItem) throws {
        id = item.id.uuidString
        kind = item.kind.rawValue
        let data = try JSONEncoder().encode(item.payload)
        payload = String(decoding: data, as: UTF8.self)
        if case .image(let fileName, _, _) = item.payload {
            imageFileName = fileName
        } else {
            imageFileName = nil
        }
        searchText = item.searchText
        sourceAppBundleID = item.sourceAppBundleID
        sourceAppName = item.sourceAppName
        createdAt = item.createdAt
        lastUsedAt = item.lastUsedAt
        pinned = item.pinned
    }

    func item() throws -> ClipboardItem {
        let decoded = try JSONDecoder().decode(ClipboardPayload.self, from: Data(payload.utf8))
        return ClipboardItem(
            id: UUID(uuidString: id) ?? UUID(),
            payload: decoded,
            sourceAppBundleID: sourceAppBundleID,
            sourceAppName: sourceAppName,
            createdAt: createdAt,
            lastUsedAt: lastUsedAt,
            pinned: pinned
        )
    }
}
