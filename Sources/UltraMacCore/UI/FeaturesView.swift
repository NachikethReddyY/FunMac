import AppKit
import SwiftUI

/// Every feature the app can install, grouped by category, with a search
/// field. Installed cards open the feature's page or remove it; the rest offer
/// Install. All state changes go through `HubModel`.
struct FeaturesView: View {
    let model: LauncherModel

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 16, alignment: .top)]

    var body: some View {
        let rowsByID = Dictionary(uniqueKeysWithValues: model.hub.libraryRows.map { ($0.id, $0) })
        let sections = ModuleCatalog.grouped(matching: model.featuresQuery)

        ScrollView {
            if sections.isEmpty {
                ContentUnavailableView(
                    "No features match",
                    systemImage: "magnifyingglass",
                    description: Text("Try a different search.")
                )
                .frame(maxWidth: .infinity, minHeight: 300)
            } else {
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(sections.indices, id: \.self) { index in
                        let (category, entries) = sections[index]
                        VStack(alignment: .leading, spacing: 12) {
                            Text(category.title)
                                .font(.title3.bold())
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                                ForEach(entries.compactMap { rowsByID[$0.id] }) { row in
                                    FeatureCard(
                                        row: row,
                                        onInstall: { model.hub.install(id: row.id) },
                                        onOpen: { model.sidebarSelection = .module(row.id) },
                                        onRemove: { confirmRemove(row) }
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
        .searchable(text: searchBinding, placement: .toolbar, prompt: "Search features")
        .navigationTitle("Features")
    }

    private var searchBinding: Binding<String> {
        Binding(
            get: { model.featuresQuery },
            set: { model.featuresQuery = $0 }
        )
    }

    /// Asks before removing. Removing keeps the feature's settings.
    private func confirmRemove(_ row: HubModel.LibraryRow) {
        let alert = NSAlert()
        alert.messageText = "Remove \(row.name)?"
        alert.informativeText = "It stops and leaves the installed list. Its settings are kept."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Remove")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        if alert.runModal() == .alertFirstButtonReturn {
            model.hub.remove(id: row.id)
        }
    }
}

/// One catalog feature: tinted symbol, name, summary (two lines at most),
/// status capsule, and its actions. Uses system colors only, so light and
/// dark mode both work.
private struct FeatureCard: View {
    let row: HubModel.LibraryRow
    let onInstall: () -> Void
    let onOpen: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Image(systemName: row.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.blue)
                    .frame(width: 44, height: 44)
                    .background { Circle().fill(Color.blue.opacity(0.15)) }
                Spacer()
                Text(row.isInstalled ? "Installed" : "Not installed")
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(row.isInstalled ? Color.green : Color.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(row.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(row.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            HStack {
                Spacer()
                if row.isInstalled {
                    Button("Remove", role: .destructive, action: onRemove)
                        .buttonStyle(.bordered)
                        .accessibilityHint("Removes \(row.name) after confirmation")
                    Button("Open", action: onOpen)
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                        .accessibilityHint("Opens \(row.name)'s page")
                } else {
                    Button("Install", action: onInstall)
                        .buttonStyle(.borderedProminent)
                        .tint(.blue)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
