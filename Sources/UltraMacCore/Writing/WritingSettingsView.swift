import AppKit
import ApplicationServices
import SwiftUI

struct WritingSettingsView: View {
    let store: WritingSettingsStore
    var ignoredWordsCleared: @MainActor () -> Void = {}
    /// Called whenever the page finds Accessibility allowed.
    var accessibilityAllowed: @MainActor () -> Void = {}
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        Form {
            Section("Underlines") {
                Toggle("Underline mistakes as I type", isOn: binding(\.underlineAsYouType))
                Toggle("Spelling", isOn: binding(\.underlineSpelling))
                    .disabled(!store.value.underlineAsYouType)
                Toggle("Grammar", isOn: binding(\.underlineGrammar))
                    .disabled(!store.value.underlineAsYouType)
                footnote("Works in apps that share their text with Accessibility, such as Mail, Notes, Pages, Safari and TextEdit. Anywhere else, select text and press ⌃⌥G.")
                LabeledContent("Accessibility") {
                    if trusted {
                        Text("Allowed")
                    } else {
                        Button("Allow…") { PermissionKind.accessibility.request() }
                    }
                }
            }

            Section("Rewrite") {
                Picker("Default tone", selection: binding(\.defaultTone)) {
                    ForEach(RewriteTone.allCases) { tone in
                        Text(tone.title).tag(tone)
                    }
                }
                footnote(WritingRewriters.message(for: .current)
                    ?? "Runs on this Mac with Apple Intelligence. Nothing is sent anywhere.")
            }

            Section("Apps") {
                if store.value.excludedBundleIDs.isEmpty {
                    Text("No excluded apps")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.value.excludedBundleIDs, id: \.self) { bundleID in
                    appRow(bundleID)
                }
                footnote("Password fields, password managers and terminals are never checked.")
            }

            Section("Ignored Words") {
                LabeledContent {
                    Button("Clear Ignored Words…", role: .destructive, action: clearIgnoredWords)
                        .disabled(store.ignoredWords.isEmpty)
                } label: {
                    Text(store.ignoredWords.count == 1 ? "1 word" : "\(store.ignoredWords.count) words")
                }
            }

            Section("Privacy") {
                footnote("Text is checked on this Mac by macOS's spelling and grammar checker and Apple Intelligence. Nothing is sent, saved or logged.")
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshTrust)
        // Coming back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshTrust()
        }
    }

    private func appRow(_ bundleID: String) -> some View {
        let name = Self.appName(bundleID)
        return LabeledContent {
            Button("Remove", systemImage: "minus.circle") { store.include(bundleID: bundleID) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Remove")
                .accessibilityLabel("Remove \(name)")
        } label: {
            Text(name)
        }
        .contextMenu {
            Button("Remove") { store.include(bundleID: bundleID) }
        }
    }

    private static func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func binding<Value>(_ key: WritableKeyPath<WritingSettings, Value>) -> Binding<Value> {
        Binding(get: { store.value[keyPath: key] }, set: { new in store.update { $0[keyPath: key] = new } })
    }

    private func refreshTrust() {
        trusted = AXIsProcessTrusted()
        if trusted { accessibilityAllowed() }
    }

    private func clearIgnoredWords() {
        guard Confirm.destructive("Clear ignored words?", "You can’t undo this.", action: "Clear") else { return }
        store.clearIgnoredWords()
        ignoredWordsCleared()
    }
}
