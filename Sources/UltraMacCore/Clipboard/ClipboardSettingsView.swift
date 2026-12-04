import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings sections for clipboard history: how much to keep, which apps to
/// ignore, and clearing.
struct ClipboardSettingsView: View {
    let store: ClipboardStore?

    @State private var retentionLimit: Int = 200
    /// 0 keeps items until the limit pushes them out.
    @State private var retentionDays: Int = 14
    @State private var ignoredApps: [String] = []
    @State private var message: String?

    private static let limits = [50, 100, 200, 500, 1000]
    private static let periods = [1, 7, 14, 30, 90]

    var body: some View {
        Section("History") {
            Picker("Keep up to", selection: Binding(get: { retentionLimit }, set: { retentionLimit = $0; save() })) {
                ForEach(Self.including(retentionLimit, in: Self.limits), id: \.self) {
                    Text("\($0) items").tag($0)
                }
            }
            Picker("Remove unpinned items", selection: Binding(get: { retentionDays }, set: { retentionDays = $0; save() })) {
                Text("Never").tag(0)
                ForEach(Self.including(retentionDays, in: Self.periods).filter { $0 > 0 }, id: \.self) {
                    Text($0 == 1 ? "After 1 day" : "After \($0) days").tag($0)
                }
            }
        }
        .onAppear(perform: load)

        Section {
            ForEach(ignoredApps, id: \.self) { bundleID in
                LabeledContent {
                    Button {
                        ignoredApps.removeAll { $0 == bundleID }
                        save()
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove")
                    .accessibilityLabel("Remove \(Self.name(of: bundleID))")
                } label: {
                    Text(Self.name(of: bundleID))
                    Text(bundleID)
                }
            }
            Menu("Add App") {
                ForEach(runningApps(), id: \.bundleIdentifier) { app in
                    Button(app.localizedName ?? app.bundleIdentifier ?? "App") { add(app.bundleIdentifier) }
                }
                Divider()
                Button("Choose…", action: chooseApp)
            }
            .fixedSize()
        } header: {
            Text("Excluded Apps")
        } footer: {
            Text("Copies made in these apps are never recorded.")
        }

        Section {
            LabeledContent {
                Button("Clear Unpinned…") { clear(includePinned: false) }
                Button("Clear All…", role: .destructive) { clear(includePinned: true) }
            } label: {
                Text("Clear history")
                if let message { Text(message) }
            }
            .disabled(store == nil)
        }
    }

    /// The offered values, plus the saved one when it is not among them.
    private static func including(_ value: Int, in values: [Int]) -> [Int] {
        values.contains(value) ? values : (values + [value]).sorted()
    }

    private static func name(of bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    private func runningApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && !ignoredApps.contains($0.bundleIdentifier!) }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Exclude"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        add(Bundle(url: url)?.bundleIdentifier)
    }

    private func add(_ bundleID: String?) {
        guard let bundleID, !ignoredApps.contains(bundleID) else { return }
        ignoredApps.append(bundleID)
        save()
    }

    private func load() {
        guard let policy = store?.policy else { return }
        retentionLimit = policy.retentionLimit
        retentionDays = policy.retentionDays ?? 0
        ignoredApps = policy.ignoredBundleIDs.sorted { Self.name(of: $0) < Self.name(of: $1) }
    }

    /// Writes the current values to the store. Applying the policy removes
    /// anything it no longer allows.
    private func save() {
        guard let store else { return }
        var policy = store.policy
        policy.retentionLimit = retentionLimit
        policy.retentionDays = retentionDays > 0 ? retentionDays : nil
        policy.ignoredBundleIDs = Set(ignoredApps)
        do {
            try store.updatePolicy(policy)
            message = nil
        } catch {
            message = "Could not save: \(error.localizedDescription)"
        }
    }

    private func clear(includePinned: Bool) {
        guard let store, Confirm.destructive(
            includePinned ? "Clear all clipboard history?" : "Clear unpinned clipboard history?",
            "You can’t undo this.", action: "Clear"
        ) else { return }
        do {
            try store.clear(includePinned: includePinned)
            message = includePinned ? "History cleared." : "Unpinned items cleared."
        } catch {
            message = "Could not clear: \(error.localizedDescription)"
        }
    }
}
