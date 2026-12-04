import SwiftUI

struct EmojiSettingsView: View {
    let defaults: UserDefaults
    let frequency: EmojiFrequencyStore
    @State private var suggestionsEnabled: Bool

    init(defaults: UserDefaults, frequency: EmojiFrequencyStore) {
        self.defaults = defaults
        self.frequency = frequency
        _suggestionsEnabled = State(initialValue: defaults.object(forKey: EmojiModule.suggestionsKey) as? Bool ?? true)
    }

    var body: some View {
        Form {
            Section("Suggestions") {
                Toggle("Suggest emoji with Apple Intelligence when nothing matches", isOn: $suggestionsEnabled)
                    .onChange(of: suggestionsEnabled) { _, enabled in
                        defaults.set(enabled, forKey: EmojiModule.suggestionsKey)
                    }
                Text(EmojiSuggestions.message(for: .current) ?? "Runs on this Mac. Nothing is sent anywhere.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Frequently Used") {
                Button("Clear Frequently Used…", role: .destructive) {
                    guard Confirm.destructive("Clear frequently used emoji?", "You can’t undo this.", action: "Clear") else { return }
                    frequency.clear()
                }
            }
        }
        .formStyle(.grouped)
    }
}
