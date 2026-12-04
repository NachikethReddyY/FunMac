import SwiftUI

/// Compact Poke controls at the top of the launcher panel. Every control is
/// bound straight to `PokeModule`, which is observable, so a hotkey that
/// flips Poke or Presentation Mode updates these switches at once.
struct PokeControlsView: View {
    let poke: PokeModule

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            controlRow(
                "Poke", shortcut: poke.shortcutLabel(actionID: PokeModule.toggleActionID),
                isOn: Binding(get: { poke.isPokeRunning }, set: { poke.setPokeRunning($0) })
            )
            controlRow(
                "Presentation Mode", shortcut: poke.shortcutLabel(actionID: PokeModule.presentationActionID),
                isOn: Binding(get: { poke.isPresentationActive }, set: { poke.setPresentation($0) })
            )
            controlRow(
                "Sound", shortcut: nil,
                isOn: Binding(get: { poke.settings.soundEnabled }, set: { poke.settings.soundEnabled = $0 })
            )
            HStack(spacing: 8) {
                Image(systemName: "speaker.fill")
                    .foregroundStyle(.secondary)
                Slider(
                    value: Binding(get: { poke.settings.volume }, set: { poke.settings.volume = $0 }),
                    in: 0...1
                )
                .controlSize(.small)
                .accessibilityLabel("Tap sound volume")
                Image(systemName: "speaker.wave.3.fill")
                    .foregroundStyle(.secondary)
            }
            .disabled(!poke.settings.soundEnabled)

            if let message = poke.presentationError ?? poke.hotkeyError {
                Text(message.replacingOccurrences(of: "\n", with: " "))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(message)
            }
        }
    }

    private func controlRow(_ title: String, shortcut: String?, isOn: Binding<Bool>) -> some View {
        HStack {
            Toggle(title, isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
            Spacer()
            if let shortcut {
                Text(shortcut)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Shortcut \(shortcut)")
            }
        }
    }
}
