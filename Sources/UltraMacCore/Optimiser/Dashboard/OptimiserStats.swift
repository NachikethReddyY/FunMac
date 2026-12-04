import Foundation

/// What the optimiser has done, worked out from the ledger. Pure: no I/O, no UI.
public struct OptimiserStats: Equatable, Sendable {
    /// Totals for one watched folder.
    public struct Folder: Equatable, Sendable, Identifiable {
        public var id: String { folder }
        public var folder: String
        public var files: Int
        public var bytesSaved: Int64

        public init(folder: String, files: Int, bytesSaved: Int64) {
            self.folder = folder
            self.files = files
            self.bytesSaved = bytesSaved
        }
    }

    /// Files replaced with a result.
    public var filesOptimised: Int
    public var bytesSaved: Int64
    /// Mean of each replaced file's reduction, as a fraction. Negative if conversions grew files.
    public var averageReduction: Double
    /// Time spent on every file with a measured duration, whatever the outcome.
    public var timeSpent: TimeInterval
    public var biggestWin: SavingsRecord?
    /// Folders with at least one replaced file, most saved first.
    public var byFolder: [Folder]
    /// Bytes saved in the seven calendar days ending today.
    public var thisWeek: Int64
    /// Bytes saved in the seven days before those.
    public var lastWeek: Int64

    /// The change from last week to this one, as a fraction. `nil` when there is nothing to compare with.
    public var weekChange: Double? {
        guard lastWeek > 0 else { return nil }
        return Double(thisWeek - lastWeek) / Double(lastWeek)
    }

    public static func from(_ records: [SavingsRecord], now: Date, calendar: Calendar) -> OptimiserStats {
        let today = calendar.startOfDay(for: now)
        let thisWeekStart = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        let lastWeekStart = calendar.date(byAdding: .day, value: -13, to: today) ?? today

        var stats = OptimiserStats(
            filesOptimised: 0, bytesSaved: 0, averageReduction: 0, timeSpent: 0,
            biggestWin: nil, byFolder: [], thisWeek: 0, lastWeek: 0
        )
        var reductions = 0.0
        var folders: [String: Folder] = [:]

        for record in records {
            stats.timeSpent += record.durationSeconds ?? 0
            guard record.outcome == .replaced else { continue }
            let saved = record.bytesSaved
            stats.filesOptimised += 1
            stats.bytesSaved += saved
            if record.bytesBefore > 0 { reductions += Double(saved) / Double(record.bytesBefore) }
            if saved > (stats.biggestWin?.bytesSaved ?? 0) { stats.biggestWin = record }

            var folder = folders[record.folderPath] ?? Folder(folder: record.folderPath, files: 0, bytesSaved: 0)
            folder.files += 1
            folder.bytesSaved += saved
            folders[record.folderPath] = folder

            let day = calendar.startOfDay(for: record.date)
            if day >= thisWeekStart && day <= today {
                stats.thisWeek += saved
            } else if day >= lastWeekStart && day < thisWeekStart {
                stats.lastWeek += saved
            }
        }
        if stats.filesOptimised > 0 { stats.averageReduction = reductions / Double(stats.filesOptimised) }
        stats.byFolder = folders.values.sorted {
            $0.bytesSaved != $1.bytesSaved ? $0.bytesSaved > $1.bytesSaved : $0.folder < $1.folder
        }
        return stats
    }
}
