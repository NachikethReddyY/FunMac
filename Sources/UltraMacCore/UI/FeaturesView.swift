import SwiftUI

/// Every feature the app can install, grouped by category, with a search
/// field. All state changes go through `HubModel`.
struct FeaturesView: View {
    let model: LauncherModel

    var body: some View {
        let rows = Dictionary(uniqueKeysWithValues: model.hub.libraryRows.map { ($0.id, $0) })
        let sections = ModuleCatalog.grouped(matching: model.featuresQuery)

        Group {
            if sections.isEmpty {
                ContentUnavailableView.search(text: model.featuresQuery)
            } else {
                Form {
                    ForEach(sections, id: \.0) { category, entries in
                        Section(category.title) {
                            ForEach(entries.compactMap { rows[$0.id] }) { row in
                                featureRow(row)
                            }
                        }
                    }
                }
                .formStyle(.grouped)
            }
        }
        .searchable(
            text: Binding(get: { model.featuresQuery }, set: { model.featuresQuery = $0 }),
            placement: .toolbar, prompt: "Search"
        )
        .navigationTitle("All Features")
    }

    private func featureRow(_ row: HubModel.LibraryRow) -> some View {
        HStack(spacing: 12) {
            Image(systemName: row.symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name)
                Text(row.summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if row.isInstalled {
                Button("Open") { model.sidebarSelection = .module(row.id) }
                    .accessibilityLabel("Open \(row.name)")
            } else {
                Button("Install") { model.hub.install(id: row.id) }
                    .accessibilityLabel("Install \(row.name)")
            }
        }
        .padding(.vertical, 2)
        .contextMenu {
            if row.isInstalled {
                Button("Open") { model.sidebarSelection = .module(row.id) }
                Button("Remove…") { remove(row) }
            } else {
                Button("Install") { model.hub.install(id: row.id) }
            }
        }
    }

    private func remove(_ row: HubModel.LibraryRow) {
        guard Confirm.destructive(
            "Remove \(row.name)?", "It stops and leaves the sidebar. Its settings are kept.", action: "Remove"
        ) else { return }
        model.hub.remove(id: row.id)
    }
}
