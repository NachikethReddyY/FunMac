import Foundation
import Testing
@testable import UltraMacCore

struct OptimiserStatsTests {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func day(_ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: 12))!
    }

    private func record(
        _ name: String, day number: Int = 30, folder: String = "/tmp/a", before: Int64, after: Int64,
        outcome: Outcome = .replaced, duration: Double? = nil
    ) -> SavingsRecord {
        SavingsRecord(
            date: day(number), fileName: name, folderPath: folder, automationName: "Shrink",
            steps: [.optimise(.nearLossless)], inputKind: .png, outputKind: .png,
            bytesBefore: before, bytesAfter: after, engineID: "test", outcome: outcome, durationSeconds: duration
        )
    }

    @Test func totalsAveragesAndBiggestWinCountOnlyReplacedFiles() {
        let stats = OptimiserStats.from([
            record("a", before: 1_000, after: 500, duration: 1),
            record("b", before: 4_000, after: 3_000, duration: 2),
            record("c", before: 100, after: 200, outcome: .keptLarger, duration: 0.5),
            record("d", before: 900, after: 900, outcome: .failed),
        ], now: day(30), calendar: calendar)
        #expect(stats.filesOptimised == 2)
        #expect(stats.bytesSaved == 1_500)
        #expect(abs(stats.averageReduction - 0.375) < 1e-9)
        #expect(stats.timeSpent == 3.5)
        #expect(stats.biggestWin?.fileName == "b")
    }

    @Test func foldersAreOrderedBySavings() {
        let stats = OptimiserStats.from([
            record("a", folder: "/tmp/small", before: 100, after: 90),
            record("b", folder: "/tmp/big", before: 1_000, after: 500),
            record("c", folder: "/tmp/big", before: 1_000, after: 900),
            record("d", folder: "/tmp/none", before: 100, after: 200, outcome: .keptLarger),
        ], now: day(30), calendar: calendar)
        #expect(stats.byFolder.map(\.folder) == ["/tmp/big", "/tmp/small"])
        #expect(stats.byFolder.first?.files == 2)
        #expect(stats.byFolder.first?.bytesSaved == 600)
    }

    @Test func comparesTheLastSevenDaysWithTheSevenBefore() {
        let stats = OptimiserStats.from([
            record("today", day: 30, before: 1_000, after: 700),
            record("edge", day: 24, before: 1_000, after: 700),
            record("previous", day: 23, before: 1_000, after: 600),
            record("oldest", day: 17, before: 1_000, after: 900),
            record("ancient", day: 16, before: 1_000, after: 0),
        ], now: day(30), calendar: calendar)
        #expect(stats.thisWeek == 600)
        #expect(stats.lastWeek == 500)
        #expect(abs((stats.weekChange ?? 0) - 0.2) < 1e-9)
        #expect(OptimiserStats.from([], now: day(30), calendar: calendar).weekChange == nil)
    }

    @Test func recordsWrittenBeforeDurationsStillDecode() throws {
        let encoder = JSONEncoder()
        let data = try encoder.encode([record("old", before: 10, after: 5)])
        #expect(!String(decoding: data, as: UTF8.self).contains("durationSeconds"))
        let decoded = try JSONDecoder().decode([SavingsRecord].self, from: data)
        #expect(decoded.first?.durationSeconds == nil)
        #expect(OptimiserStats.from(decoded, now: day(30), calendar: calendar).timeSpent == 0)
    }

    @Test func ledgerBatchesWritesAndFlushSavesTheRest() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ultramac-ledger-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("ledger.json")
        let ledger = LedgerStore(fileURL: file, saveInterval: .seconds(60))
        await ledger.append(record("first", before: 10, after: 5))
        await ledger.append(record("second", before: 10, after: 5))
        #expect(await LedgerStore(fileURL: file).all().map(\.fileName) == ["first"])
        await ledger.flush()
        #expect(await LedgerStore(fileURL: file).all().map(\.fileName) == ["first", "second"])
    }
}
