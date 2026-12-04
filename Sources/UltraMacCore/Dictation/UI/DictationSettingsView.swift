import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Transcription, dictionary and cleanup on one page. Every row is a name, a
/// line saying what it does, and its control.
struct DictationSettingsView: View {
    let controller: DictationController

    private var store: DictationSettingsStore { controller.settings }

    var body: some View {
        Form {
            TranscriptionSection(controller: controller)
            DictionarySection(store: store)
            CleanupSection(controller: controller)
            OutputSection(store: store)
            WhileDictatingSection(store: store)
        }
        .formStyle(.grouped)
        .onAppear { controller.refreshModelState() }
    }
}

/// A row title with its explanation underneath.
struct SettingLabel: View {
    let title: String
    let detail: String

    init(_ title: String, _ detail: String) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        Text(title)
        Text(detail)
    }
}

struct TranscriptionSection: View {
    let controller: DictationController

    private var store: DictationSettingsStore { controller.settings }

    private static let languages: [(String, String)] = [
        ("", "Automatic"), ("en-US", "English (US)"), ("en-GB", "English (UK)"), ("en-IN", "English (India)"),
        ("en-SG", "English (Singapore)"), ("hi-IN", "Hindi"), ("es-ES", "Spanish"), ("fr-FR", "French"),
        ("de-DE", "German"), ("it-IT", "Italian"), ("pt-BR", "Portuguese (Brazil)"), ("zh-CN", "Chinese"),
        ("ja-JP", "Japanese"), ("ko-KR", "Korean"),
    ]

    var body: some View {
        let settings = store.value
        Section("Transcription") {
            Picker(selection: store.binding(\.engine)) {
                Text("This Mac · Parakeet v3").tag(SpeechEngineKind.parakeetV3)
                Text("This Mac · Parakeet v2, English").tag(SpeechEngineKind.parakeetV2)
                Text("This Mac · Apple Speech").tag(SpeechEngineKind.apple)
                Text("Cloud or local server").tag(SpeechEngineKind.cloud)
            } label: {
                SettingLabel("Transcribe with", "Where your speech is turned into text.")
            }
            if settings.engine.isParakeet {
                LabeledContent {
                    SpeechModelControl(controller: controller)
                } label: {
                    SettingLabel("Speech model", modelDetail)
                }
            }
            if settings.engine == .cloud {
                CloudEndpointFields(endpoint: store.binding(\.cloudSpeech))
            }
            Picker(selection: store.binding(\.language)) {
                ForEach(Self.languages, id: \.0) { Text($0.1).tag($0.0) }
                if !Self.languages.contains(where: { $0.0 == settings.language }) {
                    Text(settings.language).tag(settings.language)
                }
            } label: {
                SettingLabel("Language", settings.engine.isParakeet
                    ? "Parakeet works out the language itself."
                    : "Automatic uses your Mac’s language. The first use of a language downloads it.")
            }
            .disabled(settings.engine.isParakeet)
            MicrophonePicker(controller: controller)
            Picker(selection: store.binding(\.noiseRemoval)) {
                ForEach(NoiseRemovalLevel.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel("Remove background noise", "LocalVQE filters the recording on this Mac. Parakeet handles noise well on its own, and strong filtering can make it worse.")
            }
            Toggle(isOn: store.binding(\.voiceDetection)) {
                SettingLabel("Silence filtering", settings.engine == .apple
                    ? "Apple Speech handles silence itself."
                    : "Trims silence and ignores recordings where nobody spoke.")
            }
            .disabled(settings.engine == .apple)
            Toggle(isOn: store.binding(\.removeFillers)) {
                SettingLabel("Remove filler words", "Takes out “um”, “uh” and doubled words.")
            }
            Toggle(isOn: Binding(
                get: { store.value.wordsOnScreen },
                set: { on in
                    if on, !ScreenCapturer.hasPermission { ScreenCapturer.requestPermission() }
                    store.value.wordsOnScreen = on
                }
            )) {
                SettingLabel("Words on screen", settings.wordsOnScreen && !ScreenCapturer.hasPermission
                    ? "Allow Screen Recording in System Settings for this to work."
                    : "Reads names in the front window as spelling hints. The picture is never saved.")
            }
        }
    }

    private var modelDetail: String {
        switch controller.modelState {
        case .needsDownload: "About 500 MB, downloaded once."
        case .preparing(let fraction): "Getting ready: \(Int(fraction * 100))%"
        case .ready: "Downloaded and ready."
        case .failed(let reason): reason
        }
    }
}

struct DictionarySection: View {
    let store: DictationSettingsStore

    @State private var words = ""
    @State private var selected: UUID?
    @State private var alias = ""
    @State private var trigger = ""
    @State private var expansion = ""
    @State private var status: String?

    var body: some View {
        let settings = store.value
        Section("Dictionary") {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your dictionary")
                    Text("Names and terms to spell your way, saved on this Mac.").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    TextField("Add words", text: $words, prompt: Text("Add words, separated by commas"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(add)
                    Button("Add", action: add).disabled(words.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if !settings.dictionary.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(settings.dictionary) { entry in chip(entry) }
                    }
                }
                if let entry = settings.dictionary.first(where: { $0.id == selected }) {
                    HStack {
                        TextField("Often heard as", text: $alias, prompt: Text("How “\(entry.term)” gets misheard, separated by commas"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { saveAliases(entry.id) }
                        Button("Save") { saveAliases(entry.id) }
                    }
                }
            }
            Toggle(isOn: store.binding(\.learnCorrections)) {
                SettingLabel("Learn from my corrections", "Fix a misspelled word after dictating and it is suggested here. Read on this Mac only.")
            }
            Toggle(isOn: store.binding(\.autoAddCorrections)) {
                SettingLabel("Add automatically", "As soon as you fix a name or term. A pill says so, with Undo.")
            }
            .disabled(!settings.learnCorrections)
            ForEach(settings.suggestions) { suggestion in
                LabeledContent {
                    Button("Add") { store.value.accept(suggestion.id) }
                    Button("Dismiss") { store.value.dismiss(suggestion.id) }
                } label: {
                    SettingLabel(suggestion.correction.corrected, "You changed “\(suggestion.correction.heard)”\(suggestion.count > 1 ? " \(suggestion.count) times" : "")")
                }
            }
            LabeledContent {
                Button("Import…", action: importFile)
                Button("Export…", action: exportFile).disabled(settings.dictionary.isEmpty)
            } label: {
                SettingLabel("Vocabulary files", status ?? "A CSV with a word per row and, optionally, how it gets misheard.")
            }
            DisclosureGroup("Snippets (\(settings.snippets.count))") {
                ForEach(settings.snippets) { snippet in
                    LabeledContent {
                        Button("Remove") { store.value.snippets.removeAll { $0.id == snippet.id } }
                    } label: {
                        SettingLabel("“\(snippet.trigger)”", snippet.expansion)
                    }
                }
                TextField("When you say", text: $trigger, prompt: Text("my calendar link"))
                TextField("Type this", text: $expansion, axis: .vertical).lineLimit(1...6)
                Button("Add snippet") {
                    store.value.snippets.append(Snippet(trigger: trigger.trimmingCharacters(in: .whitespaces), expansion: expansion))
                    trigger = ""
                    expansion = ""
                }
                .disabled(trigger.trimmingCharacters(in: .whitespaces).isEmpty || expansion.isEmpty)
            }
        }
    }

    private func chip(_ entry: VocabularyEntry) -> some View {
        HStack(spacing: 5) {
            Button(entry.term) {
                selected = selected == entry.id ? nil : entry.id
                alias = entry.soundsLike.joined(separator: ", ")
            }
            .buttonStyle(.plain)
            .help(entry.soundsLike.isEmpty ? "Add how it gets misheard" : "Also heard as: \(entry.soundsLike.joined(separator: ", "))")
            Button {
                store.value.dictionary.removeAll { $0.id == entry.id }
            } label: {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Remove \(entry.term)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(selected == entry.id ? AnyShapeStyle(Color.accentColor.opacity(0.3)) : AnyShapeStyle(.quaternary), in: Capsule())
    }

    private func add() {
        for word in words.split(separator: ",") { store.value.addToDictionary(String(word)) }
        words = ""
    }

    private func saveAliases(_ id: UUID) {
        if let index = store.value.dictionary.firstIndex(where: { $0.id == id }) {
            store.value.dictionary[index].soundsLike = alias.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        selected = nil
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "vocabulary.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try VocabularyCSV.export(store.value.dictionary).write(to: url, atomically: true, encoding: .utf8)
            status = "Exported \(store.value.dictionary.count) words."
        } catch {
            status = error.localizedDescription
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            let entries = url.pathExtension.lowercased() == "json"
                ? try JSONDecoder().decode([VocabularyEntry].self, from: Data(text.utf8))
                : VocabularyCSV.entries(from: text)
            guard !entries.isEmpty else { throw DictationError("No words were found in that file.") }
            var settings = store.value
            for entry in entries {
                settings.addToDictionary(entry.term)
                for alias in entry.soundsLike { settings.addToDictionary(entry.term, heardAs: alias) }
            }
            store.value = settings
            status = "Imported \(entries.count) words."
        } catch {
            status = error.localizedDescription
        }
    }
}

struct WhileDictatingSection: View {
    let store: DictationSettingsStore

    var body: some View {
        let settings = store.value
        Section("While you dictate") {
            Picker(selection: store.binding(\.otherAudio)) {
                ForEach(OtherAudio.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel("Other audio", settings.otherAudio == .pause
                    ? "Pauses music and videos and resumes what it paused. Music and Spotify ask for permission once."
                    : "What happens to sound already playing.")
            }
            if settings.otherAudio == .lower {
                LabeledContent {
                    Slider(value: store.binding(\.otherAudioLevel), in: 0...0.9, step: 0.05).frame(width: 200)
                    Text("\(Int((settings.otherAudioLevel * 100).rounded()))%").monospacedDigit().frame(width: 42, alignment: .trailing)
                } label: {
                    SettingLabel("Volume while dictating", "A share of the current volume. 0% is silent.")
                }
            }
            Toggle(isOn: store.binding(\.stopPhraseEnabled)) {
                SettingLabel("Stop phrase", "Say it at the end of hands-free dictation to finish and type. The phrase itself is left out.")
            }
            if settings.stopPhraseEnabled {
                TextField("Phrase", text: store.binding(\.stopPhrase), prompt: Text(StopPhrase.standard))
            }
            Picker(selection: store.binding(\.keepMicOpenSeconds)) {
                Text("Off").tag(0)
                Text("30 seconds").tag(30)
                Text("1 minute").tag(60)
                Text("3 minutes").tag(180)
                Text("10 minutes").tag(600)
            } label: {
                SettingLabel("Keep mic open after dictating", "The next dictation starts with no wait. macOS shows the microphone dot, and a Bluetooth headset stays in call quality.")
            }
            Picker(selection: store.binding(\.indicator)) {
                ForEach(IndicatorPlacement.allCases) { Text($0.title).tag($0) }
            } label: {
                SettingLabel("Recording indicator", "Where the pill appears.")
            }
            Toggle(isOn: store.binding(\.confirmLongCancel)) {
                SettingLabel("Confirm long cancels", "After 10 seconds of recording, Escape has to be pressed twice.")
            }
            Toggle(isOn: store.binding(\.failureNotices)) {
                SettingLabel("Failure notices", "Says why when cleanup fails and the basic text is typed instead.")
            }
        }
    }
}

struct OutputSection: View {
    let store: DictationSettingsStore

    var body: some View {
        Section("Output") {
            Toggle(isOn: store.binding(\.spokenSymbols)) {
                SettingLabel("Spoken symbols", "“hashtag”, “colon”, “forward slash”, “backslash”, “underscore”, and addresses such as “github dot com slash docs”.")
            }
            Toggle(isOn: store.binding(\.spokenCommands)) {
                SettingLabel("Spoken formatting", "“New line”, “new paragraph”, “open quote … close quote” and “scratch that”.")
            }
            Toggle(isOn: store.binding(\.fixMisheard)) {
                SettingLabel("Fix misheard words", "Apple Intelligence corrects clearly misheard words, using the window title and the text before the cursor. On this Mac only.")
            }
            Toggle(isOn: store.binding(\.neutralVoice)) {
                SettingLabel("Neutral voice", "Rewrites into calm, plain wording. Every dictation goes through the model.")
            }
            Toggle(isOn: store.binding(\.pasteWhereYouAre)) {
                SettingLabel("Paste where you are", "If you move while dictating, types into the field you are in when it is ready. Otherwise it is copied.")
            }
        }
    }
}

struct CleanupSection: View {
    let controller: DictationController

    private var store: DictationSettingsStore { controller.settings }

    var body: some View {
        let settings = store.value
        Section("Cleanup") {
            Toggle(isOn: Binding(
                get: { store.value.cleanup != .off },
                set: { store.value.cleanup = $0 ? .s1Apple : .off }
            )) {
                SettingLabel("Clean up transcripts", "Fixes punctuation, self-corrections and layout. A cleanup model gets the text, never the audio.")
            }
            if settings.cleanup != .off {
                Picker(selection: store.binding(\.cleanup)) {
                    Text("This Mac · S1-mini, then Apple Intelligence").tag(CleanupKind.s1Apple)
                    Text("This Mac · Apple Intelligence").tag(CleanupKind.apple)
                    Text("This Mac · S1-mini by Superwhisper").tag(CleanupKind.s1mini)
                    Text("Cloud or local server").tag(CleanupKind.cloud)
                    Text("Basic rules, no model").tag(CleanupKind.rules)
                } label: {
                    SettingLabel("Clean up with", detail)
                }
                if settings.cleanup.usesS1 {
                    S1ModelRow(controller: controller)
                }
                if settings.cleanup == .cloud {
                    CloudEndpointFields(endpoint: store.binding(\.cloudCleanup))
                }
                Toggle(isOn: store.binding(\.skipCleanSentences)) {
                    SettingLabel("Skip clean sentences", "Types a short sentence at once when there is nothing to fix.")
                }
                Toggle(isOn: store.binding(\.numbersAsDigits)) {
                    SettingLabel("Numbers as digits", "Can over-convert, such as “1 of the best”.")
                }
            }
        }
    }

    private var detail: String {
        switch store.value.cleanup {
        case .apple: LocalModelStatus.current.cleanupMessage
        case .s1Apple: "S1-mini removes fillers and punctuates, then Apple Intelligence formats it. Two passes take a little longer."
        case .s1mini: "A small model made only for transcripts. English. Ignores styles’ written instructions."
        case .cloud: "Your transcript is sent to this address."
        case .rules: "Filler words, spoken commands and your dictionary."
        case .off: ""
        }
    }
}

struct S1ModelRow: View {
    let controller: DictationController

    var body: some View {
        LabeledContent {
            switch controller.s1State {
            case .needsDownload: Button("Download") { controller.downloadS1() }
            case .preparing(let fraction): ProgressView(value: fraction).frame(width: 110)
            case .ready: Label("Ready", systemImage: "checkmark").foregroundStyle(.green)
            case .failed: Button("Try again") { controller.downloadS1() }
            }
        } label: {
            SettingLabel(S1Mini.displayName, state)
        }
    }

    private var state: String {
        switch controller.s1State {
        case .needsDownload: "462 MB, downloaded once. Apache 2.0."
        case .preparing(let fraction): "Downloading: \(Int(fraction * 100))%"
        case .ready: "Downloaded. Runs on this Mac."
        case .failed(let reason): reason
        }
    }
}

/// Lays children out left to right, wrapping to new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, origin) in zip(subviews, arrange(subviews, width: bounds.width).origins) {
            view.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += line + spacing
                line = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, size.height)
        }
        return (origins, CGSize(width: widest, height: y + line))
    }
}
