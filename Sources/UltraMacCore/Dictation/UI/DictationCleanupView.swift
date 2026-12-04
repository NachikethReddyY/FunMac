import AppKit
import SwiftUI

/// A place to clean up any text: paste it or take the last dictation, run it
/// through a model, compare models, fix the result and teach the dictionary.
struct DictationCleanupView: View {
    let controller: DictationController

    @State private var input = ""
    @State private var styleID = DictationStyle.natural.id
    @State private var model: CleanupKind?
    @State private var result = ""
    @State private var original = ""
    @State private var summary: String?
    @State private var comparison: [Run] = []
    @State private var running = false
    @State private var learned: String?

    private struct Run: Identifiable {
        let kind: CleanupKind
        let text: String
        let seconds: Double
        let note: String?
        var id: String { kind.rawValue }
    }

    private var store: DictationSettingsStore { controller.settings }

    var body: some View {
        Form {
            Section("Text to clean") {
                editor($input, label: "Text to clean", height: 110)
                HStack {
                    Button("Paste") { input = NSPasteboard.general.string(forType: .string) ?? input }
                    Button("Use last dictation") { input = controller.lastRawText ?? input }
                        .disabled(controller.lastRawText == nil)
                    Spacer()
                    Button("Clear") { clear() }.disabled(input.isEmpty && result.isEmpty)
                }
            }
            Section {
                Picker(selection: $styleID) {
                    ForEach(store.value.styles) { Text($0.name).tag($0.id) }
                } label: {
                    SettingLabel("Style", "How the result should read.")
                }
                Picker(selection: $model) {
                    Text("Your setting").tag(CleanupKind?.none)
                    Text("S1-mini, then Apple").tag(CleanupKind?.some(.s1Apple))
                    Text("Apple Intelligence").tag(CleanupKind?.some(.apple))
                    Text(S1Mini.displayName).tag(CleanupKind?.some(.s1mini))
                    Text("Cloud or local server").tag(CleanupKind?.some(.cloud))
                    Text("Basic rules").tag(CleanupKind?.some(.rules))
                } label: {
                    SettingLabel("Model", "Try another without changing your setting.")
                }
                HStack {
                    if running { ProgressView().controlSize(.small) }
                    Spacer()
                    Button("Compare on-device models") { compare() }.disabled(running || input.isEmpty)
                    Button("Clean up") { clean() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(.borderedProminent)
                        .disabled(running || input.isEmpty)
                }
            }
            if !result.isEmpty || summary != nil {
                Section {
                    editor($result, label: "Result", height: 110)
                    HStack {
                        Button("Copy") { controller.copy(result) }
                        Button("Learn my edits") { learn() }
                            .disabled(result == original)
                            .help("Fix a word in the result, then teach it to the dictionary.")
                        Spacer()
                        if let summary { Text(summary).font(.caption).foregroundStyle(.secondary) }
                    }
                    if let learned { Text(learned).font(.caption).foregroundStyle(.secondary) }
                } header: {
                    Text("Result")
                }
            }
            if !comparison.isEmpty {
                Section("Comparison") {
                    ForEach(comparison) { run in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(name(run.kind)).font(.headline)
                                Text(String(format: "%.2f s", run.seconds)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                Spacer()
                                Button("Copy") { controller.copy(run.text) }
                                Button(store.value.cleanup == run.kind ? "In use" : "Use this model") {
                                    store.value.cleanup = run.kind
                                }
                                .disabled(store.value.cleanup == run.kind)
                            }
                            Text(run.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            if let note = run.note { Text(note).font(.caption).foregroundStyle(.orange) }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            Section {
                editor(store.binding(\.systemPrompt), label: "System prompt", height: 150, monospaced: true)
                Button("Restore the default prompt") { store.value.systemPrompt = CleanupPrompt.defaultSystemPrompt }
                    .disabled(store.value.systemPrompt == CleanupPrompt.defaultSystemPrompt)
            } header: {
                Text("System prompt")
            } footer: {
                Text("Used by Apple Intelligence and cloud models, before the style’s instructions. S1-mini has a fixed prompt.")
            }
        }
        .formStyle(.grouped)
    }

    private func editor(_ text: Binding<String>, label: String, height: CGFloat, monospaced: Bool = false) -> some View {
        TextEditor(text: text)
            .font(monospaced ? .system(.callout, design: .monospaced) : .body)
            .scrollContentBackground(.hidden)
            .padding(6)
            .frame(minHeight: height)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel(label)
    }

    private var style: DictationStyle {
        store.value.styles.first { $0.id == styleID } ?? .natural
    }

    private func name(_ kind: CleanupKind) -> String {
        switch kind {
        case .apple: "Apple Intelligence"
        case .s1Apple: "S1-mini, then Apple"
        case .s1mini: S1Mini.displayName
        case .cloud: "Cloud"
        case .rules: "Basic rules"
        case .off: "Off"
        }
    }

    private func clear() {
        input = ""
        result = ""
        original = ""
        summary = nil
        comparison = []
        learned = nil
    }

    private func clean() {
        running = true
        learned = nil
        let kind = model ?? store.value.cleanup
        Task {
            let start = ContinuousClock.now
            let output = await controller.preview(input, style: style, cleanup: kind)
            let seconds = (ContinuousClock.now - start) / .seconds(1)
            result = output.text
            original = output.text
            summary = output.note.map { "Basic rules used: \($0)" }
                ?? "\(name(output.usedModel ? kind : .rules)) · \(String(format: "%.2f s", seconds))"
            running = false
        }
    }

    private func compare() {
        running = true
        comparison = []
        var kinds: [CleanupKind] = [.rules]
        if LocalModelStatus.current == .available { kinds.append(.apple) }
        if controller.s1State == .ready {
            kinds.append(.s1mini)
            if LocalModelStatus.current == .available { kinds.append(.s1Apple) }
        }
        Task {
            for kind in kinds {
                let start = ContinuousClock.now
                let output = await controller.preview(input, style: style, cleanup: kind)
                comparison.append(Run(kind: kind, text: output.text, seconds: (ContinuousClock.now - start) / .seconds(1), note: output.note))
            }
            running = false
        }
    }

    private func learn() {
        let found = controller.learn(from: original, to: result)
        original = result
        learned = found.isEmpty
            ? "No new spellings found. Only fixes to names and terms are learned."
            : "Learned: " + found.map { "\($0.heard) → \($0.corrected)" }.joined(separator: ", ")
    }
}
