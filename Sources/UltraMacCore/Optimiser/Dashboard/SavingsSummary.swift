import Foundation

/// Bytes saved on one calendar day. `day` is the start of that day in the
/// calendar supplied to `SavingsSummary.from`.
public struct DaySaving: Equatable, Sendable, Identifiable {
    public var id: Date { day }
    public var day: Date
    public var bytesSaved: Int64

    public init(day: Date, bytesSaved: Int64) {
        self.day = day
        self.bytesSaved = bytesSaved
    }
}

/// Aggregates the savings ledger for the dashboard. Pure value type: no I/O,
/// no UI, so it can be built on any thread and diffed by SwiftUI.
public struct SavingsSummary: Equatable, Sendable {
    public var totalBytesSaved: Int64
    public var filesReplaced: Int
    public var filesKeptLarger: Int
    public var filesFailed: Int
    public var savedToday: Int64
    public var savedLast7Days: Int64
    /// Exactly 14 entries, oldest first, ending on `now`'s calendar day.
    public var byDay: [DaySaving]
    /// Total bytes saved, keyed by the kind of the *input* file.
    public var byKind: [ImageKind: Int64]

    public init(
        totalBytesSaved: Int64 = 0,
        filesReplaced: Int = 0,
        filesKeptLarger: Int = 0,
        filesFailed: Int = 0,
        savedToday: Int64 = 0,
        savedLast7Days: Int64 = 0,
        byDay: [DaySaving] = [],
        byKind: [ImageKind: Int64] = [:]
    ) {
        self.totalBytesSaved = totalBytesSaved
        self.filesReplaced = filesReplaced
        self.filesKeptLarger = filesKeptLarger
        self.filesFailed = filesFailed
        self.savedToday = savedToday
        self.savedLast7Days = savedLast7Days
        self.byDay = byDay
        self.byKind = byKind
    }

    public static func from(
        _ records: [SavingsRecord],
        now: Date,
        calendar: Calendar
    ) -> SavingsSummary {
        let today = calendar.startOfDay(for: now)
        let firstDay = calendar.date(byAdding: .day, value: -13, to: today) ?? today
        let seventhDay = calendar.date(byAdding: .day, value: -6, to: today) ?? today

        var totalBytesSaved: Int64 = 0
        var filesReplaced = 0
        var filesKeptLarger = 0
        var filesFailed = 0
        var savedToday: Int64 = 0
        var savedLast7Days: Int64 = 0
        var buckets: [Date: Int64] = [:]
        var byKind: [ImageKind: Int64] = [:]

        for record in records {
            let saved = record.bytesSaved
            totalBytesSaved += saved
            byKind[record.inputKind, default: 0] += saved

            switch record.outcome {
            case .replaced: filesReplaced += 1
            case .keptLarger: filesKeptLarger += 1
            case .failed: filesFailed += 1
            }

            let day = calendar.startOfDay(for: record.date)
            if day >= firstDay && day <= today {
                buckets[day, default: 0] += saved
            }
            if day == today {
                savedToday += saved
            }
            if day >= seventhDay && day <= today {
                savedLast7Days += saved
            }
        }

        var byDay: [DaySaving] = []
        for offset in 0..<14 {
            guard let day = calendar.date(byAdding: .day, value: offset - 13, to: today) else {
                continue
            }
            byDay.append(DaySaving(day: day, bytesSaved: buckets[day] ?? 0))
        }

        return SavingsSummary(
            totalBytesSaved: totalBytesSaved,
            filesReplaced: filesReplaced,
            filesKeptLarger: filesKeptLarger,
            filesFailed: filesFailed,
            savedToday: savedToday,
            savedLast7Days: savedLast7Days,
            byDay: byDay,
            byKind: byKind
        )
    }

    /// Saved bytes as a fraction of the bytes before for replaced records.
    /// Returns 0 when there are no replaced records (or nothing to divide by).
    public static func percentSaved(_ records: [SavingsRecord]) -> Double {
        let replaced = records.filter { $0.outcome == .replaced }
        let before = replaced.reduce(Int64(0)) { $0 + $1.bytesBefore }
        guard before > 0 else { return 0 }
        let saved = replaced.reduce(Int64(0)) { $0 + $1.bytesSaved }
        return Double(saved) / Double(before)
    }
}
