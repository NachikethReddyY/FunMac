import SwiftUI

/// The Optimiser page in the expanded window: the savings dashboard, plus pause, clear and the latest notice.
struct OptimiserPage: View {
    let service: OptimiserService
    @State private var confirmingClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let notice = service.notice {
                Label(notice, systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
            }
            OptimiserDashboardView(
                records: service.recent,
                isPaused: service.settings.isPaused,
                onTogglePause: { service.setPaused(!service.settings.isPaused) }
            )
            HStack {
                Spacer()
                Button("Clear history…", role: .destructive) { confirmingClear = true }
                    .disabled(service.recent.isEmpty)
            }
            .padding(20)
        }
        .navigationTitle("Optimiser")
        .confirmationDialog("Clear the savings history?", isPresented: $confirmingClear) {
            Button("Clear history", role: .destructive) { service.clearHistory() }
        } message: {
            Text("This only clears the list. Files that were already optimised are not changed.")
        }
    }
}
