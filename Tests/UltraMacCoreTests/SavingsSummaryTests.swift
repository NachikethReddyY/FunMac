import Foundation
import Testing
@testable import UltraMacCore

struct SavingsSummaryTests {
    /// A fixed, UTC Gregorian calendar keeps midnight bucketing deterministic.
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func at(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        hour: Int = 12,
        minute: Int = 0
    ) -> Date {
        let components = DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        )
        return calendar.date(from: components)!
    }

    private func record(
        on date: Date,
        before: Int64,
        after: Int64,
        outcome: Outcome = .replaced,
        kind: ImageKind = .png
    ) -> SavingsRecord {
        SavingsRecord(
            date: date,
            fileName: "shot.\(kind.fileExtension)",
            folderPath: "/Users/test/Pictures",
            automationName: "Shrink",
            steps: [.optimise(.nearLossless)],
            inputKind: kind,
            outputKind: kind,
            bytesBefore: before,
            bytesAfter: after,
            engineID: "test-engine",
            outcome: outcome,
            detail: outcome == .failed ? "encoder failed" : ""
        )
    }

    @Test func testTotalsAndOutcomeCounts() {
        let records = [
            record(on: at(2026, 11, 30, hour: 9), before: 1_000, after: 400),
            record(on: at(2026, 11, 30, hour: 10), before: 500, after: 200),
            record(on: at(2026, 11, 30, hour: 11), before: 100, after: 200, outcome: .keptLarger),
            record(on: at(2026, 11, 30, hour: 12), before: 300, after: 0, outcome: .failed),
        ]

        let summary = SavingsSummary.from(records, now: at(2026, 11, 30), calendar: calendar)

        #expect(summary.totalBytesSaved == 900)
        #expect(summary.filesReplaced == 2)
        #expect(summary.filesKeptLarger == 1)
        #expect(summary.filesFailed == 1)
    }

    @Test func testPercentSavedUsesOnlyReplacedRecords() {
        let records = [
            record(on: at(2026, 11, 30, hour: 9), before: 1_000, after: 400),
            record(on: at(2026, 11, 30, hour: 10), before: 500, after: 200),
            record(on: at(2026, 11, 30, hour: 11), before: 100, after: 200, outcome: .keptLarger),
            record(on: at(2026, 11, 30, hour: 12), before: 300, after: 0, outcome: .failed),
        ]

        let percent = SavingsSummary.percentSaved(records)
        #expect(abs(percent - 0.6) < 1e-9)
    }

    @Test func testPercentSavedIsZeroWithoutReplacedRecords() {
        #expect(SavingsSummary.percentSaved([]) == 0)
        #expect(SavingsSummary.percentSaved([
            record(on: at(2026, 11, 30), before: 100, after: 200, outcome: .keptLarger),
            record(on: at(2026, 11, 30), before: 300, after: 0, outcome: .failed),
        ]) == 0)
    }

    @Test func testBucketsAreBasedOnCalendarMidnight() {
        let now = at(2026, 11, 30, hour: 17, minute: 45)
        let records = [
            // Just after midnight counts as today.
            record(on: at(2026, 11, 30, hour: 0, minute: 1), before: 1_000, after: 400),
            // Just before midnight belongs to yesterday, not today.
            record(on: at(2026, 11, 29, hour: 23, minute: 59), before: 500, after: 200),
            // First day of the seven-day window.
            record(on: at(2026, 11, 24, hour: 0, minute: 0), before: 200, after: 100),
            // One day before that window, still inside the fourteen-day chart.
            record(on: at(2026, 11, 23, hour: 23, minute: 59), before: 400, after: 100),
            // Outside the chart.
            record(on: at(2026, 11, 16, hour: 12), before: 700, after: 500),
            // After `now` is not part of today, seven days or the chart.
            record(on: at(2026, 12, 1, hour: 0, minute: 1), before: 900, after: 100),
        ]

        let summary = SavingsSummary.from(records, now: now, calendar: calendar)

        #expect(summary.savedToday == 600)
        #expect(summary.savedLast7Days == 1_000)
        // The total covers the whole ledger, including older and future records.
        #expect(summary.totalBytesSaved == 2_300)

        #expect(summary.byDay[13].day == at(2026, 11, 30, hour: 0))
        #expect(summary.byDay[13].bytesSaved == 600)
        #expect(summary.byDay[12].day == at(2026, 11, 29, hour: 0))
        #expect(summary.byDay[12].bytesSaved == 300)
        #expect(summary.byDay[7].bytesSaved == 100)
        #expect(summary.byDay[6].bytesSaved == 300)
        #expect(summary.byDay[0].bytesSaved == 0)
    }

    @Test func testByKindUsesInputKind() {
        let records = [
            record(on: at(2026, 11, 30, hour: 9), before: 1_000, after: 400, kind: .png),
            record(on: at(2026, 11, 30, hour: 10), before: 500, after: 300, kind: .png),
            record(on: at(2026, 11, 30, hour: 11), before: 400, after: 100, kind: .jpeg),
            record(on: at(2026, 11, 30, hour: 12), before: 100, after: 200, outcome: .keptLarger, kind: .heic),
            record(on: at(2026, 11, 30, hour: 13), before: 300, after: 0, outcome: .failed, kind: .gif),
        ]

        let summary = SavingsSummary.from(records, now: at(2026, 11, 30), calendar: calendar)

        #expect(summary.byKind[.png] == 800)
        #expect(summary.byKind[.jpeg] == 300)
    }

    @Test func testByDayHasFourteenConsecutiveDaysOldestFirst() {
        let now = at(2026, 11, 30, hour: 9, minute: 30)
        let summary = SavingsSummary.from([], now: now, calendar: calendar)

        let expectedDays = (0..<14).map { offset in
            calendar.date(byAdding: .day, value: offset - 13, to: calendar.startOfDay(for: now))!
        }
        #expect(summary.byDay.count == 14)
        #expect(summary.byDay.map(\.day) == expectedDays)
        #expect(summary.byDay.allSatisfy { $0.bytesSaved == 0 })
        #expect(summary.byDay.last?.id == summary.byDay.last?.day)
    }
}
