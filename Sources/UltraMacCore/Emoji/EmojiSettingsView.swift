import SwiftUI

struct EmojiSettingsView: View {
    let defaults: UserDefaults
    let frequency: EmojiFrequencyStore
    @State private var suggestionsEnabled: Bool
    @State private var gifKey = ""
    @State private var hasGIFKey: Bool
    @State private var gifKeyError: String?

    init(defaults: UserDefaults, frequency: EmojiFrequencyStore) {
        self.defaults = defaults
        self.frequency = frequency
        _suggestionsEnabled = State(initialValue: defaults.object(forKey: EmojiModule.suggestionsKey) as? Bool ?? true)
        _hasGIFKey = State(initialValue: GIFKeyStore(defaults: defaults).hasKey)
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

            Section("GIFs") {
                Text("GIF search uses KLIPY. Only what you type in GIF mode is sent. Emoji search stays on this Mac.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack {
                    SecureField("KLIPY key", text: $gifKey)
                        .onSubmit(saveGIFKey)
                    Button("Save Key", action: saveGIFKey)
                        .disabled(trimmedGIFKey.isEmpty)
                }
                LabeledContent {
                    Button("Remove Key…", role: .destructive, action: removeGIFKey)
                        .disabled(!hasGIFKey)
                } label: {
                    Text(hasGIFKey ? "A key is saved" : "No key saved")
                    if let gifKeyError {
                        Text(gifKeyError).foregroundStyle(.red)
                    }
                }
                Link("Get a Free Key", destination: KlipyAPI.keyPage)
            }

            Section("Frequently Used") {
                Button("Clear Frequently Used…", role: .destructive) {
                    guard Confirm.destructive("Clear frequently used emoji?", "You can’t undo this.", action: "Clear") else { return }
                    frequency.clear()
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { hasGIFKey = keyStore.hasKey }
    }

    private var keyStore: GIFKeyStore { GIFKeyStore(defaults: defaults) }

    private var trimmedGIFKey: String { gifKey.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func saveGIFKey() {
        // Removing goes through its own button, which asks first.
        guard !trimmedGIFKey.isEmpty else { return }
        storeGIFKey(trimmedGIFKey)
    }

    private func removeGIFKey() {
        guard Confirm.destructive(
            "Remove the KLIPY key?", "GIF search stops working until you save a key again.", action: "Remove Key"
        ) else { return }
        storeGIFKey("")
    }

    private func storeGIFKey(_ key: String) {
        do {
            try keyStore.save(key)
            gifKey = ""
            gifKeyError = nil
        } catch {
            gifKeyError = error.localizedDescription
        }
        hasGIFKey = keyStore.hasKey
    }
}
