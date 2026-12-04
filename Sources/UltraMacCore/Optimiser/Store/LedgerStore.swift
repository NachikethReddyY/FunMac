import Foundation

/// Keeps the savings ledger on disk. Newest last. Capped so the file stays small.
/// Stored under the existing `FunMac` support folder, which keeps saved data where it already is (decision D7).
public actor LedgerStore {
    public static let maxRecords = 5_000

    private let fileURL: URL
    private let saveInterval: Duration
    private var records: [SavingsRecord]
    private var isDirty = false
    private var lastSave: ContinuousClock.Instant?
    private var pendingSave: Task<Void, Never>?

    /// Appends are written at most once per `saveInterval`, because each write is the whole file.
    public init(fileURL: URL = LedgerStore.defaultURL, saveInterval: Duration = .seconds(2)) {
        self.fileURL = fileURL
        self.saveInterval = saveInterval
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder.ledger.decode([SavingsRecord].self, from: data) {
            records = decoded
        } else {
            records = []
        }
    }

    public static var defaultURL: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("FunMac/Optimiser", isDirectory: true)
            .appendingPathComponent("ledger.json")
    }

    public func all() -> [SavingsRecord] { records }

    public func append(_ record: SavingsRecord) {
        records.append(record)
        if records.count > Self.maxRecords {
            records.removeFirst(records.count - Self.maxRecords)
        }
        isDirty = true
        scheduleSave()
    }

    public func clear() {
        records = []
        isDirty = true
        flush()
    }

    /// Writes anything not yet on disk.
    public func flush() {
        pendingSave?.cancel()
        pendingSave = nil
        if isDirty { save() }
    }

    private func scheduleSave() {
        guard pendingSave == nil else { return }
        let wait = lastSave.map { saveInterval - (ContinuousClock.now - $0) } ?? .zero
        guard wait > .zero else {
            save()
            return
        }
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    private func save() {
        lastSave = .now
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder.ledger.encode(records)
            try data.write(to: fileURL, options: .atomic)
            isDirty = false
        } catch {
            NSLog("UltraMac optimiser: could not save ledger: \(error)")
        }
    }
}

extension JSONEncoder {
    static var ledger: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    static var ledger: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
