import Foundation

/// Keeps the savings ledger on disk. Newest last. Capped so the file stays small.
/// Stored under the existing `FunMac` support folder, which keeps saved data where it already is (decision D7).
public actor LedgerStore {
    public static let maxRecords = 5_000

    private let fileURL: URL
    private var records: [SavingsRecord]

    public init(fileURL: URL = LedgerStore.defaultURL) {
        self.fileURL = fileURL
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
        save()
    }

    public func clear() {
        records = []
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder.ledger.encode(records)
            try data.write(to: fileURL, options: .atomic)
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
