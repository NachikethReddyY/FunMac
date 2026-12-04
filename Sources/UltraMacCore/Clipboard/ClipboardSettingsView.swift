import SwiftUI

/// Settings for clipboard history: how much to keep, which apps to ignore,
/// and clearing.
struct ClipboardSettingsView: View {
    let store: ClipboardStore?

    @State private var retentionLimit: Int = 200
    @State private var expiresAfterDays: Bool = true
    @State private var retentionDays: Int = 14
    @State private var ignoredApps: String = ""
    @State private var message: String?

    var body: some View {
        Form {
            Stepper("Keep up to \(retentionLimit) items", value: $retentionLimit, in: 20...1000, step: 20)
                .onChange(of: retentionLimit) { save() }

            Toggle("Remove unpinned items after", isOn: $expiresAfterDays)
                .onChange(of: expiresAfterDays) { save() }
            if expiresAfterDays {
                Stepper("\(retentionDays) days", value: $retentionDays, in: 1...90)
                    .onChange(of: retentionDays) { save() }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Never record copies from these apps (one bundle ID per line):")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $ignoredApps)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 70)
                    .onChange(of: ignoredApps) { save() }
            }

            HStack {
                Button("Clear Unpinned") { clear(includePinned: false) }
                Button("Clear Everything", role: .destructive) { clear(includePinned: true) }
                Spacer()
                if let message {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: load)
    }

    private func load() {
        guard let policy = store?.policy else { return }
        retentionLimit = policy.retentionLimit
        expiresAfterDays = policy.retentionDays != nil
        retentionDays = policy.retentionDays ?? 14
        ignoredApps = policy.ignoredBundleIDs.sorted().joined(separator: "\n")
    }

    /// Writes the current form values to the store. Applying the policy
    /// removes anything it no longer allows.
    private func save() {
        guard let store else { return }
        let apps = ignoredApps
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        var policy = store.policy
        policy.retentionLimit = retentionLimit
        policy.retentionDays = expiresAfterDays ? retentionDays : nil
        policy.ignoredBundleIDs = Set(apps)
        do {
            try store.updatePolicy(policy)
            message = nil
        } catch {
            message = "Could not save: \(error.localizedDescription)"
        }
    }

    private func clear(includePinned: Bool) {
        guard let store else { return }
        do {
            try store.clear(includePinned: includePinned)
            message = includePinned ? "History cleared" : "Unpinned items cleared"
        } catch {
            message = "Could not clear: \(error.localizedDescription)"
        }
    }
}
