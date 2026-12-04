import Charts
import SwiftUI

/// The Optimiser page's sections: what it has saved, the folders it watches,
/// and the files it handled lately.
struct OptimiserSettingsView: View {
    let service: OptimiserService

    var body: some View {
        savings
        OptimiserRulesView(service: service)
        recent
    }

    private var savings: some View {
        let summary = SavingsSummary.from(service.recent, now: Date(), calendar: .current)
        return Section("Savings") {
            Toggle(isOn: Binding(get: { service.settings.isPaused }, set: { service.setPaused($0) })) {
                Text("Pause optimising")
                if let notice = service.notice { Text(notice) }
            }
            LabeledContent("Saved in total") {
                Text("\(Self.bytes(summary.totalBytesSaved)), \(Self.percent(SavingsSummary.percentSaved(service.recent))) of the original size")
            }
            LabeledContent("Today", value: Self.bytes(summary.savedToday))
            LabeledContent("Last 7 days", value: Self.bytes(summary.savedLast7Days))
            LabeledContent(
                "Files",
                value: "\(summary.filesReplaced) replaced, \(summary.filesKeptLarger) kept, \(summary.filesFailed) failed"
            )
            if summary.totalBytesSaved > 0 {
                Chart(summary.byDay) { item in
                    BarMark(
                        x: .value("Day", item.day, unit: .day),
                        y: .value("Saved", item.bytesSaved)
                    )
                }
                .chartYAxis {
                    AxisMarks { value in
                        AxisGridLine()
                        AxisValueLabel { Text(Self.bytes(Int64(value.as(Double.self) ?? 0))) }
                    }
                }
                .frame(height: 140)
                .accessibilityLabel("Bytes saved on each of the last 14 days")
            }
        }
    }

    private var recent: some View {
        let records = service.recent.sorted { $0.date > $1.date }.prefix(20)
        return Section("Recent Files") {
            if records.isEmpty {
                Text("Optimised files appear here.").foregroundStyle(.secondary)
            } else {
                ForEach(Array(records)) { record in row(record) }
                LabeledContent("History") {
                    Button("Clear…", role: .destructive, action: clear)
                }
            }
        }
    }

    private func row(_ record: SavingsRecord) -> some View {
        let folder = (record.folderPath as NSString).lastPathComponent
        return LabeledContent {
            VStack(alignment: .trailing, spacing: 2) {
                Label(Self.title(record.outcome), systemImage: Self.symbol(record.outcome))
                Text("\(Self.bytes(record.bytesBefore)) → \(Self.bytes(record.bytesAfter))")
                    .font(.subheadline.monospacedDigit())
            }
        } label: {
            Text(record.fileName).lineLimit(1).truncationMode(.middle)
            Text(record.outcome == .failed && !record.detail.isEmpty ? record.detail : "\(record.automationName) · \(folder)")
        }
    }

    private func clear() {
        guard Confirm.destructive(
            "Clear the savings history?", "Only the list is cleared. Optimised files are not changed.", action: "Clear"
        ) else { return }
        service.clearHistory()
    }

    private static func title(_ outcome: Outcome) -> String {
        switch outcome {
        case .replaced: "Replaced"
        case .keptLarger: "Kept original"
        case .failed: "Failed"
        }
    }

    private static func symbol(_ outcome: Outcome) -> String {
        switch outcome {
        case .replaced: "checkmark.circle"
        case .keptLarger: "equal.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    private static func bytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: bytes)
    }

    private static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }
}
