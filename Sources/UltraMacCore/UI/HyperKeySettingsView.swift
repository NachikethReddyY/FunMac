import SwiftUI

/// Hyper Key controls: key picker, chord options, tap-alone action, and recovery.
/// Reads and writes through `HyperKeyModel`. The Hyper Key feature page embeds it.
struct HyperKeySettingsView: View {
    let model: HyperKeyModel

    var body: some View {
        Form {
            Section {
                Picker("Key", selection: Binding(
                    get: { model.selectedKey },
                    set: { model.select($0) }
                )) {
                    Text("None").tag(HyperKeyKey?.none)
                    ForEach(HyperKeyKey.allCases, id: \.self) { key in
                        Text(key.displayName).tag(Optional(key))
                    }
                }
                if model.selectedKey != nil {
                    Toggle("Also hold Shift", isOn: Binding(
                        get: { model.includeShift },
                        set: { model.setIncludeShift($0) }
                    ))
                    Toggle("Show ✦ for ⌃⌥⇧⌘ in labels", isOn: Binding(
                        get: { model.replaceWithGlyph },
                        set: { model.setReplaceWithGlyph($0) }
                    ))
                    Picker("Tap alone", selection: Binding(
                        get: { model.tapAction },
                        set: { model.setTapAction($0) }
                    )) {
                        ForEach(HyperKeyTapAction.allCases, id: \.self) { action in
                            Text(action.displayName).tag(action)
                        }
                    }
                }
                if let caveat = model.caveat {
                    Text(caveat).font(.caption).foregroundStyle(.secondary)
                }
                if !model.isFeatureEnabled, model.selectedKey != nil {
                    Text("Enable Hyper Key in Features to apply this key.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let hint = model.accessibilityHint {
                    Text(hint).font(.caption).foregroundStyle(.secondary)
                    Button("Open Accessibility Settings") { model.openAccessibilitySettings() }
                }
                if let hint = model.inputMonitoringHint {
                    Text(hint).font(.caption).foregroundStyle(.secondary)
                    Button("Open Input Monitoring Settings") { model.openInputMonitoringSettings() }
                }
                if let error = model.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            } header: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.status.color)
                        .frame(width: 8, height: 8)
                    Text("Hyper Key")
                    Text(model.status.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Holding the key adds ⌃⌥⌘ to other keys, and ⇧ too when “Also hold Shift” is on. Feature shortcuts can use it. “Tap alone” sends its key when you press and release the Hyper key with no other key.")
            }

            Section {
                Button("Restore Original Keys") { model.restoreOriginalKeys() }
            } header: {
                Text("Recovery")
            } footer: {
                Text("Turns Hyper Key off and puts your original keys back.")
            }
        }
        .formStyle(.grouped)
    }
}


extension HyperKeyStatus {
    /// Green when running, orange when a permission is missing, gray when off.
    var color: Color {
        switch self {
        case .off: .gray
        case .needsPermission: .orange
        case .active: .green
        }
    }
}
