import Charts
import SwiftUI

/// Savings hero, 14-day chart and a recent-activity ledger for the optimiser.
/// All values come from `SavingsSummary`; the view holds no mutable state.
public struct OptimiserDashboardView: View {
    public var records: [SavingsRecord]
    public var isPaused: Bool
    public var onTogglePause: () -> Void

    public init(
        records: [SavingsRecord],
        isPaused: Bool,
        onTogglePause: @escaping () -> Void
    ) {
        self.records = records
        self.isPaused = isPaused
        self.onTogglePause = onTogglePause
    }

    private var summary: SavingsSummary {
        SavingsSummary.from(records, now: Date(), calendar: .current)
    }

    private var recent: [SavingsRecord] {
        records.sorted { $0.date > $1.date }.prefix(50).map { $0 }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                activityChart
                recentList
            }
            .padding(20)
        }
        .navigationTitle("File Optimiser")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(action: onTogglePause) {
                    Label(
                        isPaused ? "Resume" : "Pause",
                        systemImage: isPaused ? "play.circle" : "pause.circle"
                    )
                }
                .help(isPaused ? "Resume optimising files" : "Pause optimising files")
                .accessibilityLabel(isPaused ? "Resume optimiser" : "Pause optimiser")
            }
        }
    }

    // MARK: - Hero

    private var hero: some View {
        let percent = SavingsSummary.percentSaved(records)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Total saved")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text(formatBytes(summary.totalBytesSaved))
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .accessibilityLabel("Total saved \(formatBytes(summary.totalBytesSaved))")
                    Text("\(formatPercent(percent)) of the original size")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Saved \(formatPercent(percent)) of the original size")
                }
                Spacer(minLength: 8)
                pill(
                    title: isPaused ? "Paused" : "Active",
                    symbol: isPaused ? "pause.circle" : "checkmark.circle.fill",
                    color: isPaused ? .orange : .green
                )
            }

            Divider()

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) { heroStats }
                VStack(alignment: .leading, spacing: 14) { heroStats }
            }

            HStack(alignment: .top, spacing: 28) {
                stat(title: "Replaced", value: "\(summary.filesReplaced)")
                stat(title: "Kept larger", value: "\(summary.filesKeptLarger)")
                stat(title: "Failed", value: "\(summary.filesFailed)")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder private var heroStats: some View {
        stat(title: "Today", value: formatBytes(summary.savedToday))
        stat(title: "Last 7 days", value: formatBytes(summary.savedLast7Days))
    }

    private func stat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
                .accessibilityLabel("\(title): \(value)")
        }
    }

    private func pill(title: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            Text(title)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(.quaternary, in: Capsule())
        .foregroundStyle(color)
        .accessibilityLabel(title)
    }

    // MARK: - Chart

    private var activityChart: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Saved by day")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            Chart(summary.byDay) { item in
                BarMark(
                    x: .value("Day", item.day, unit: .day),
                    y: .value("Bytes saved", item.bytesSaved)
                )
                .foregroundStyle(.blue)
            }
            .frame(height: 180)
            .accessibilityLabel("Bytes saved on each of the last 14 days")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Ledger

    private var recentList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent files")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            if recent.isEmpty {
                ContentUnavailableView(
                    "No activity yet",
                    systemImage: "tray",
                    description: Text("Optimised files appear here.")
                )
                .frame(maxWidth: .infinity, minHeight: 180)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(recent) { record in
                        recordRow(record)
                    }
                }
            }
        }
    }

    private func recordRow(_ record: SavingsRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(record.fileName)
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityLabel("File \(record.fileName)")
                Spacer(minLength: 8)
                outcomePill(record.outcome)
            }
            Text("\(record.automationName) · \(folderName(record.folderPath))")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 8) {
                Text(formatBytes(record.bytesBefore))
                Text("→").foregroundStyle(.secondary)
                Text(formatBytes(record.bytesAfter))
                if record.bytesSaved > 0 {
                    Text("saved \(formatBytes(record.bytesSaved))")
                        .foregroundStyle(.green)
                }
            }
            .font(.subheadline)
            .accessibilityLabel(
                "\(formatBytes(record.bytesBefore)) before, \(formatBytes(record.bytesAfter)) after"
            )
            if record.outcome == .failed && !record.detail.isEmpty {
                Text(record.detail)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityLabel("Failure detail: \(record.detail)")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func outcomePill(_ outcome: Outcome) -> some View {
        switch outcome {
        case .replaced:
            pill(title: "Replaced", symbol: "checkmark.circle.fill", color: .green)
        case .keptLarger:
            pill(title: "Kept larger", symbol: "arrow.up.circle", color: .orange)
        case .failed:
            pill(title: "Failed", symbol: "exclamationmark.triangle.fill", color: .red)
        }
    }

    // MARK: - Formatting

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func formatPercent(_ fraction: Double) -> String {
        String(format: "%.1f%%", fraction * 100)
    }

    private func folderName(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }
}
