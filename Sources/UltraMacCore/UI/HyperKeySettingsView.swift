import SwiftUI

/// Hyper Key controls: key picker, chord options, tap-alone action, and recovery.
/// Reads and writes through `HyperKeyModel`. The Hyper Key feature page embeds it.
struct HyperKeySettingsView: View {
    let model: HyperKeyModel

    var body: some View {
        Section {
            Picker("Hyper key", selection: Binding(
                get: { model.selectedKey },
                set: { model.select($0) }
            )) {
                Text("None").tag(HyperKeyKey?.none)
                ForEach(HyperKeyKey.allCases, id: \.self) { key in
                    Text(key.displayName).tag(Optional(key))
                }
            }
            if model.selectedKey != nil {
                Toggle("Include Shift", isOn: Binding(
                    get: { model.includeShift },
                    set: { model.setIncludeShift($0) }
                ))
                Toggle("Show ✦ in shortcut labels", isOn: Binding(
                    get: { model.replaceWithGlyph },
                    set: { model.setReplaceWithGlyph($0) }
                ))
                Picker("Tapped alone", selection: Binding(
                    get: { model.tapAction },
                    set: { model.setTapAction($0) }
                )) {
                    ForEach(HyperKeyTapAction.allCases, id: \.self) { action in
                        Text(action.displayName).tag(action)
                    }
                }
            }
            LabeledContent("Status") {
                HStack(spacing: 6) {
                    Image(systemName: model.status.symbol)
                        .foregroundStyle(model.status.color)
                        .accessibilityHidden(true)
                    Text(model.status.title)
                }
            }
            if let hint = model.accessibilityHint {
                LabeledContent {
                    Button("Open System Settings…") { model.openAccessibilitySettings() }
                } label: {
                    Text("Accessibility")
                    Text(hint)
                }
            }
            if let hint = model.inputMonitoringHint {
                LabeledContent {
                    Button("Open System Settings…") { model.openInputMonitoringSettings() }
                } label: {
                    Text("Input Monitoring")
                    Text(hint)
                }
            }
            if let caveat = model.caveat {
                Text(caveat).foregroundStyle(.secondary)
            }
            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Key")
        } footer: {
            Text("Holding the Hyper key adds ⌃⌥⌘ to other keys, plus ⇧ when Include Shift is on.")
        }

        Section {
            LabeledContent {
                Button("Restore Original Keys") { model.restoreOriginalKeys() }
            } label: {
                Text("Recovery")
                Text("Turns Hyper Key off and puts your keys back.")
            }
        }
    }
}

extension HyperKeyStatus {
    /// Green when running, orange when a permission is missing, gray when off.
    var color: Color {
        switch self {
        case .off: .secondary
        case .needsPermission: .orange
        case .active: .green
        }
    }

    /// Differs in shape too, so color is not the only signal.
    var symbol: String {
        switch self {
        case .off: "circle"
        case .needsPermission: "exclamationmark.triangle.fill"
        case .active: "checkmark.circle.fill"
        }
    }
}
