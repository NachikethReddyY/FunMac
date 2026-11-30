import AppKit
import SwiftUI

/// The page for one installed feature: a header with its enable switch and
/// Remove, its shortcuts, its own settings, and the danger zone.
struct ModuleDetailView: View {
    let model: LauncherModel
    let moduleID: String

    private var row: HubModel.InstalledRow? {
        model.hub.installedRows.first { $0.id == moduleID }
    }

    var body: some View {
        if let row {
            Form {
                Section {
                    header(row)
                }

                if !row.actions.isEmpty {
                    Section {
                        ForEach(row.actions) { action in
                            actionRow(action)
                        }
                    } header: {
                        Text("Shortcuts")
                    } footer: {
                        Text("Run starts the action now. A shortcut runs it from anywhere while the feature is enabled.")
                    }
                }

                if let settings = model.settingsView(for: row.id) {
                    Section {
                        settings
                    } header: {
                        Text("Settings")
                    }
                }

                Section {
                    Button("Remove") { remove() }
                    Button("Delete its data…", role: .destructive) { confirmDeleteData(name: row.name) }
                } header: {
                    Text("Danger zone")
                } footer: {
                    Text("Remove stops the feature and keeps its settings. Delete its data also erases them.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(row.name)
        } else {
            ContentUnavailableView(
                "Not installed",
                systemImage: "tray",
                description: Text("Install it from Features.")
            )
        }
    }

    // MARK: Header

    @ViewBuilder
    private func header(_ row: HubModel.InstalledRow) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: row.symbol)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.blue)
                    .frame(width: 64, height: 64)
                    .background { Circle().fill(Color.blue.opacity(0.15)) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.name)
                        .font(.title.bold())
                    if !row.summary.isEmpty {
                        Text(row.summary)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack {
                Toggle("Enabled", isOn: model.isEnabledBinding(for: row.id))
                    .toggleStyle(.switch)
                Spacer()
                Button("Remove") { remove() }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: Shortcuts

    @ViewBuilder
    private func actionRow(_ action: HubModel.ActionRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(action.title, systemImage: action.symbol)
                Spacer()
                Button("Run") { model.hub.run(actionID: action.id, in: moduleID) }
                    .disabled(!action.isRunnable)
            }
            HStack(alignment: .top, spacing: 8) {
                Text("Shortcut")
                    .foregroundStyle(.secondary)
                Spacer()
                ShortcutRecorderView(
                    combo: action.effectiveShortcut,
                    conflictOwner: action.conflictOwner,
                    hyper: model.hyperKey?.service.settings ?? HyperKeySettings()
                ) { combo in
                    model.hub.setShortcut(moduleID: moduleID, actionID: action.id, combo: combo)
                }
                Button("Clear") {
                    model.hub.setShortcut(moduleID: moduleID, actionID: action.id, combo: nil)
                }
                .disabled(action.effectiveShortcut == nil)
                Button("Reset") {
                    model.hub.resetShortcut(moduleID: moduleID, actionID: action.id)
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Actions

    /// Stops and removes the feature, then returns to the Features page.
    private func remove() {
        model.hub.remove(id: moduleID)
        model.sidebarSelection = .features
    }

    private func confirmDeleteData(name: String) {
        let alert = NSAlert()
        alert.messageText = "Delete \(name)'s data?"
        alert.informativeText = "This removes \(name) and erases its settings and custom shortcuts. This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            model.hub.deleteData(id: moduleID)
            model.sidebarSelection = .features
        }
    }
}
