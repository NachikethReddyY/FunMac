import AVFoundation
import AppKit
import ApplicationServices
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// The Dictation window page, split into tabs.
struct DictationPage: View {
    let model: LauncherModel
    let dictation: DictationModule

    enum Tab: String, CaseIterable, Identifiable {
        case home = "Home"
        case settings = "Settings"
        case cleanup = "Cleanup"
        case styles = "Styles"
        case history = "History"
        case general = "General"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .home

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            Divider()
            switch tab {
            case .home: DictationHomeView(model: model, controller: dictation.controller, open: { tab = $0 })
            case .settings: DictationSettingsView(controller: dictation.controller)
            case .cleanup: DictationCleanupView(controller: dictation.controller)
            case .styles: DictationStylesView(controller: dictation.controller)
            case .history: DictationHistoryView(controller: dictation.controller)
            case .general: ModuleDetailView(model: model, moduleID: dictation.id)
            }
        }
        .navigationTitle("Dictation")
    }
}

extension DictationSettingsStore {
    /// A SwiftUI binding to one setting.
    func binding<T>(_ path: WritableKeyPath<DictationSettings, T>) -> Binding<T> {
        Binding(get: { self.value[keyPath: path] }, set: { self.value[keyPath: path] = $0 })
    }
}

// MARK: - Home

struct DictationHomeView: View {
    let model: LauncherModel
    let controller: DictationController
    let open: (DictationPage.Tab) -> Void

    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var trusted = AXIsProcessTrusted()
    @State private var practice = ""
    @State private var fileStatus: String?
    @State private var fileText: String?

    private let refresh = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                Toggle("Dictation", isOn: model.isEnabledBinding(for: DictationModule.moduleID))
                Text(usage).font(.callout).foregroundStyle(.secondary)
            }
            Section("Setup") {
                check("Microphone", done: microphone == .authorized, detail: "Needed to hear you.") {
                    Button("Allow") {
                        if microphone == .notDetermined {
                            Task {
                                _ = await AVCaptureDevice.requestAccess(for: .audio)
                                microphone = AVCaptureDevice.authorizationStatus(for: .audio)
                            }
                        } else {
                            openPrivacy("Privacy_Microphone")
                        }
                    }
                }
                check("Accessibility", done: trusted, detail: "Needed for the dictation key and for typing into other apps. If it is switched on but still shown as missing, remove Ultra Mac from the list and add it again.") {
                    Button("Open Settings") {
                        let key = "AXTrustedCheckOptionPrompt"
                        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                        openPrivacy("Privacy_Accessibility")
                    }
                }
                check("Speech model", done: controller.modelState == .ready, detail: modelDetail) {
                    SpeechModelControl(controller: controller)
                }
                if controller.settings.value.cleanup == .apple {
                    check("Apple Intelligence", done: LocalModelStatus.current == .available, detail: LocalModelStatus.current.cleanupMessage) {
                        Button("Open Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!)
                        }
                    }
                }
                if controller.settings.value.trigger == .fn {
                    LabeledContent {
                        Button("Keyboard Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                        }
                    } label: {
                        Text("fn key")
                        Text("Set “Press 🌐 key to” to “Do Nothing”, so macOS does not also react.")
                    }
                }
            }
            Section("Practice") {
                TextEditor(text: $practice)
                    .font(.body)
                    .frame(minHeight: 70)
                    .accessibilityLabel("Practice dictation here")
                Text("Click in the box, then use \(controller.settings.value.trigger == .none ? "the shortcut" : "the dictation key"). Dictating into Ultra Mac itself shows the text in a card to copy.")
                    .font(.caption).foregroundStyle(.secondary)
                if let result = controller.lastResult {
                    LabeledContent("Heard", value: result.raw)
                    LabeledContent("Written", value: result.text)
                    if let note = result.note {
                        Text("Basic rules were used: \(note)").font(.caption).foregroundStyle(.orange)
                    }
                }
            }
            stats
            Section("Audio file") {
                Button("Transcribe a file…", action: chooseFile)
                if let fileStatus { Text(fileStatus).font(.caption).foregroundStyle(.secondary) }
                if let fileText {
                    ScrollView { Text(fileText).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(maxHeight: 160)
                    Button("Copy") { controller.copy(fileText) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { controller.refreshModelState() }
        .onReceive(refresh) { _ in
            microphone = AVCaptureDevice.authorizationStatus(for: .audio)
            trusted = AXIsProcessTrusted()
        }
    }

    private var usage: String {
        let settings = controller.settings.value
        if settings.trigger == .none {
            return "Choose a dictation key in General, or give “Start or Stop Dictation” a shortcut there."
        }
        var text = "Hold \(settings.trigger.title), speak, and let go."
        if settings.doubleTapHandsFree { text += " Tap it twice to talk hands-free, then tap once to insert." }
        text += " Escape cancels."
        if controller.isRunning, !controller.isKeyArmed { text += " The key is not active yet: allow Accessibility below." }
        return text
    }

    private var modelDetail: String {
        switch controller.modelState {
        case .needsDownload: "\(controller.settings.value.engine.title): download it once to dictate offline."
        case .preparing(let fraction): "Getting the model ready: \(Int(fraction * 100))%. The first run also compiles it, which can take a few minutes."
        case .ready: controller.settings.value.engine.title
        case .failed(let reason): reason
        }
    }

    @ViewBuilder
    private var stats: some View {
        let _ = controller.historyRevision
        if let stats = try? controller.history?.stats(), stats.dictations > 0 {
            Section("Your dictation") {
                HStack {
                    tile("\(stats.wordsThisWeek)", "words this week")
                    tile("\(stats.words)", "words kept")
                    tile("\(stats.wordsPerMinute)", "words a minute")
                    tile("\(stats.minutesSaved) min", "saved over typing")
                }
                Button("Open history") { open(.history) }
            }
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func check(_ title: String, done: Bool, detail: String, @ViewBuilder fix: () -> some View) -> some View {
        LabeledContent {
            if !done { fix() }
        } label: {
            Label(title, systemImage: done ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(done ? Color.green : Color.primary)
            Text(detail)
        }
    }

    private func openPrivacy(_ anchor: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!)
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        fileStatus = "Transcribing \(url.lastPathComponent)…"
        fileText = nil
        Task {
            do {
                fileText = try await controller.transcribeFile(url).text
                fileStatus = url.lastPathComponent
            } catch {
                fileStatus = error.localizedDescription
            }
        }
    }
}

struct SpeechModelControl: View {
    let controller: DictationController

    var body: some View {
        switch controller.modelState {
        case .needsDownload:
            Button("Download") { controller.prepareModel() }
                .disabled(!controller.isRunning)
                .help(controller.isRunning ? "" : "Turn dictation on first.")
        case .preparing(let fraction):
            ProgressView(value: fraction).frame(width: 110)
        case .ready:
            Label("Ready", systemImage: "checkmark").foregroundStyle(.green)
        case .failed:
            Button("Try again") { controller.prepareModel() }.disabled(!controller.isRunning)
        }
    }
}

struct MicrophonePicker: View {
    let controller: DictationController

    var body: some View {
        let choice = Binding(
            get: { controller.settings.value.microphoneID },
            set: { controller.selectMicrophone($0) }
        )
        Picker(selection: choice) {
            MicrophoneOptions(controller: controller)
        } label: {
            SettingLabel("Microphone", detail)
        }
        .onAppear { controller.refreshMicrophones() }
    }

    private var detail: String {
        guard let active = controller.activeMicrophone else { return "No microphone found." }
        var text = "Using \(active.name). ⌃⌥M switches."
        if active.kind == .bluetooth {
            text += " A Bluetooth mic takes a moment to start, and lowers the headset’s playback quality while it records."
        }
        return text
    }
}

/// The choices, shared by the settings page and the menu bar panel.
struct MicrophoneOptions: View {
    let controller: DictationController

    var body: some View {
        let selected = controller.settings.value.microphoneID
        Text("Automatic (newest connected)").tag(MicrophoneSelection.automatic)
        Text("Follow the macOS input").tag(MicrophoneSelection.systemDefault)
        Divider()
        ForEach(controller.microphones.devices) { device in
            Label(device.kind == .virtual ? "\(device.name) (virtual)" : device.name, systemImage: device.kind.symbol)
                .tag(device.id)
        }
        if selected != MicrophoneSelection.automatic, selected != MicrophoneSelection.systemDefault,
           !controller.microphones.devices.contains(where: { $0.id == selected }) {
            Text("Chosen mic not connected (automatic for now)").tag(selected)
        }
    }
}

/// The microphone row in the menu bar panel: the device in use, and a menu of
/// the others.
struct PanelMicrophoneControl: View {
    let controller: DictationController

    var body: some View {
        Menu {
            Picker("Microphone", selection: Binding(
                get: { controller.settings.value.microphoneID },
                set: { controller.selectMicrophone($0) }
            )) {
                MicrophoneOptions(controller: controller)
            }
            .pickerStyle(.inline)
        } label: {
            Label(controller.activeMicrophone?.name ?? "Microphone", systemImage: controller.activeMicrophone?.kind.symbol ?? "mic")
                .lineLimit(1)
        }
        .accessibilityLabel("Microphone")
        .onAppear { controller.refreshMicrophones() }
    }
}

/// The last few dictations in the menu bar panel; choosing one copies it.
struct PanelRecentDictations: View {
    let controller: DictationController

    var body: some View {
        let entries = controller.recentEntries()
        Menu {
            if entries.isEmpty { Text("Nothing dictated yet") }
            ForEach(entries) { entry in
                Button(entry.text.count > 60 ? String(entry.text.prefix(60)) + "…" : entry.text) {
                    controller.copy(entry.text)
                }
            }
        } label: {
            Label("Copy a recent dictation", systemImage: "clock.arrow.circlepath")
        }
    }
}

/// Address, model and key for an OpenAI-compatible provider.
struct CloudEndpointFields: View {
    @Binding var endpoint: CloudEndpoint
    @State private var key = ""
    @State private var status: String?

    private static let presets: [(String, String)] = [
        ("Groq", "https://api.groq.com/openai/v1"),
        ("OpenAI", "https://api.openai.com/v1"),
        ("OpenRouter", "https://openrouter.ai/api/v1"),
        ("Ollama (this Mac)", "http://localhost:11434/v1"),
        ("LM Studio (this Mac)", "http://localhost:1234/v1"),
    ]

    var body: some View {
        HStack {
            TextField("API address", text: $endpoint.baseURL)
            Menu("Presets") {
                ForEach(Self.presets, id: \.1) { preset in
                    Button(preset.0) { endpoint.baseURL = preset.1 }
                }
            }
            .fixedSize()
        }
        TextField("Model name", text: $endpoint.model)
        HStack {
            SecureField("API key", text: $key, prompt: Text(status ?? "Stored in your Keychain"))
            Button("Save key") {
                do {
                    try APIKeychain.save(key, for: endpoint.baseURL)
                    status = key.isEmpty ? "Key removed" : "Key saved"
                    key = ""
                } catch {
                    status = error.localizedDescription
                }
            }
        }
        .onAppear(perform: readStatus)
        .onChange(of: endpoint.baseURL) { readStatus() }
    }

    private func readStatus() {
        status = ((try? APIKeychain.read(for: endpoint.baseURL)) ?? "").isEmpty ? "No key saved" : "A key is saved"
    }
}

// MARK: - General settings (embedded in the module page)

struct DictationBehaviorSettingsView: View {
    let store: DictationSettingsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Dictation key", selection: store.binding(\.trigger)) {
                ForEach(TriggerKey.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Press the key twice for hands-free, once to finish", isOn: store.binding(\.doubleTapHandsFree))
            Toggle("Start and stop sounds", isOn: store.binding(\.sounds))
            Toggle("Fit spacing and capitals to the text around the cursor", isOn: store.binding(\.smartSpacing))
            Picker("Insert text by", selection: store.binding(\.insertion)) {
                ForEach(InsertionMethod.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Put the clipboard back after pasting", isOn: store.binding(\.restoreClipboard))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
