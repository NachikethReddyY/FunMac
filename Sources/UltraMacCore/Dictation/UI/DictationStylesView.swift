import AppKit
import SwiftUI

/// Styles and which apps use them.
struct DictationStylesView: View {
    let controller: DictationController

    @State private var expanded: String?
    @State private var website = ""

    private var store: DictationSettingsStore { controller.settings }

    var body: some View {
        let settings = store.value
        Form {
            Section {
                stylePicker("Everywhere else", selection: store.binding(\.defaultStyleID))
                ForEach(settings.appRules) { rule in
                    HStack {
                        Image(systemName: rule.kind == .app ? "macwindow" : "globe").foregroundStyle(.secondary)
                        Text(rule.label)
                        Spacer()
                        stylePicker("Style for \(rule.label)", selection: ruleStyle(rule.id)).labelsHidden().fixedSize()
                        Button {
                            store.value.appRules.removeAll { $0.id == rule.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove rule for \(rule.label)")
                    }
                }
                Menu("Add a running app") {
                    ForEach(runningApps(), id: \.bundleIdentifier) { app in
                        Button(app.localizedName ?? app.bundleIdentifier ?? "App") { add(app) }
                    }
                }
                HStack {
                    TextField("Website", text: $website, prompt: Text("Text in the browser's window title, e.g. Linear"))
                    Button("Add website", action: addWebsite).disabled(website.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Button("Restore the built-in app list") { store.value.appRules = AppRule.builtIns }
            } header: {
                Text("Which style each app gets")
            } footer: {
                Text("Website rules apply in browsers and win over the browser's own rule.")
            }

            Section {
                ForEach(settings.styles) { style in
                    DisclosureGroup(isExpanded: Binding(
                        get: { expanded == style.id },
                        set: { expanded = $0 ? style.id : nil }
                    )) {
                        editor(style)
                    } label: {
                        Text(style.name)
                    }
                }
                HStack {
                    Button("New style") {
                        let style = DictationStyle(name: "My style")
                        store.value.styles.append(style)
                        expanded = style.id
                    }
                    Button("Restore built-in styles") {
                        let custom = store.value.styles.filter { s in !DictationStyle.builtIns.contains { $0.id == s.id } }
                        store.value.styles = DictationStyle.builtIns + custom
                    }
                }
            } header: {
                Text("Styles")
            }

        }
        .formStyle(.grouped)
    }

    private func stylePicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            ForEach(store.value.styles) { Text($0.name).tag($0.id) }
        }
    }

    private func ruleStyle(_ id: UUID) -> Binding<String> {
        Binding(
            get: { store.value.appRules.first { $0.id == id }?.styleID ?? DictationStyle.natural.id },
            set: { value in
                if let index = store.value.appRules.firstIndex(where: { $0.id == id }) {
                    store.value.appRules[index].styleID = value
                }
            }
        )
    }

    private func styleBinding<T>(_ id: String, _ path: WritableKeyPath<DictationStyle, T>, _ fallback: T) -> Binding<T> {
        Binding(
            get: { store.value.styles.first { $0.id == id }?[keyPath: path] ?? fallback },
            set: { value in
                if let index = store.value.styles.firstIndex(where: { $0.id == id }) {
                    store.value.styles[index][keyPath: path] = value
                }
            }
        )
    }

    @ViewBuilder
    private func editor(_ style: DictationStyle) -> some View {
        TextField("Name", text: styleBinding(style.id, \.name, ""))
        Toggle("Use the cleanup model", isOn: styleBinding(style.id, \.useModel, true))
        if style.useModel {
            TextField("Instructions", text: styleBinding(style.id, \.instructions, ""), axis: .vertical).lineLimit(2...8)
            Toggle("Allow heavy rewriting (for example, translation)", isOn: styleBinding(style.id, \.allowRewrite, false))
        }
        Toggle("All lower case", isOn: styleBinding(style.id, \.lowercase, false))
        Toggle("No full stop at the end", isOn: styleBinding(style.id, \.dropFinalPeriod, false))
        Toggle("Keep on one line", isOn: styleBinding(style.id, \.singleLine, false))
        if !DictationStyle.builtIns.contains(where: { $0.id == style.id }) {
            Button("Delete style", role: .destructive) {
                store.value.appRules.removeAll { $0.styleID == style.id }
                if store.value.defaultStyleID == style.id { store.value.defaultStyleID = DictationStyle.natural.id }
                store.value.styles.removeAll { $0.id == style.id }
            }
        }
    }

    private func runningApps() -> [NSRunningApplication] {
        let known = Set(store.value.appRules.filter { $0.kind == .app }.map(\.match))
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !known.contains($0.bundleIdentifier ?? "") && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func add(_ app: NSRunningApplication) {
        guard let bundle = app.bundleIdentifier else { return }
        store.value.appRules.insert(
            AppRule(kind: .app, match: bundle, label: app.localizedName ?? bundle, styleID: store.value.defaultStyleID),
            at: 0
        )
    }

    private func addWebsite() {
        let name = website.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        store.value.appRules.insert(AppRule(kind: .website, match: name, label: name, styleID: store.value.defaultStyleID), at: 0)
        website = ""
    }

}

// MARK: - History

struct DictationHistoryView: View {
    let controller: DictationController

    @State private var query = ""
    @State private var starredOnly = false
    @State private var showingRaw: Set<String> = []
    @State private var retrying: UUID?
    @State private var fixing: String?
    @State private var fixText = ""
    @State private var wording: String?
    @State private var word = ""
    @State private var retryStatus: String?

    var body: some View {
        let _ = controller.historyRevision
        let _ = controller.failedRevision
        let failed = controller.failedRecordings
        let entries = (try? controller.history?.entries(matching: query, starredOnly: starredOnly, limit: 300)) ?? []
        Form {
            statistics
            Section {
                TextField("Search", text: $query, prompt: Text("Search text or app"))
                Toggle("Starred only", isOn: $starredOnly)
                Toggle("Save history", isOn: controller.settings.binding(\.saveHistory))
                Picker("Keep for", selection: controller.settings.binding(\.historyDays)) {
                    Text("1 day").tag(1)
                    Text("3 days").tag(3)
                    Text("1 week").tag(7)
                    Text("30 days").tag(30)
                    Text("1 year").tag(365)
                    Text("Until deleted").tag(0)
                }
                Button("Delete all history…", role: .destructive, action: confirmDeleteAll)
            } footer: {
                Text("Recent dictations are below. Stored on this Mac. Audio is saved only when a dictation fails, and deleted once retried or after this period. Starred entries are kept.")
            }
            if !failed.isEmpty {
                Section("Failed, ready to retry") {
                    ForEach(failed) { failedRow($0) }
                    if let retryStatus { Text(retryStatus).font(.caption).foregroundStyle(.secondary) }
                }
            }
            if entries.isEmpty {
                Section {
                    Text(controller.history == nil ? "Turn dictation on to see history." : "Nothing here yet.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(grouped(entries), id: \.day) { group in
                Section(group.day.formatted(date: .abbreviated, time: .omitted)) {
                    ForEach(group.entries) { entry in
                        row(entry)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func saveWord() {
        controller.addVocabulary(word)
        wording = nil
    }

    @ViewBuilder
    private var statistics: some View {
        if let stats = try? controller.history?.stats(), stats.dictations > 0 {
            Section("Statistics") {
                HStack {
                    tile("\(stats.wordsToday)", "words today")
                    tile("\(stats.wordsThisWeek)", "this week")
                    tile("\(stats.words)", "all time")
                    tile("\(stats.wordsPerMinute)", "a minute")
                    tile("\(stats.minutesSaved) min", "saved")
                }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .bottom, spacing: 4) {
                        let peak = max(1, stats.lastDays.max() ?? 1)
                        ForEach(Array(stats.lastDays.enumerated()), id: \.offset) { _, words in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(words > 0 ? Color.accentColor : Color.secondary.opacity(0.25))
                                .frame(height: 3 + 41 * CGFloat(words) / CGFloat(peak))
                                .frame(maxWidth: .infinity)
                                .help("\(words) words")
                        }
                    }
                    .frame(height: 46, alignment: .bottom)
                    .accessibilityElement()
                    .accessibilityLabel("Words per day over the last two weeks")
                    Text("Last 14 days · \(stats.dictations) dictations\(stats.busiestHour.map { " · busiest around \(hour($0))" } ?? "")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func hour(_ value: Int) -> String {
        Calendar.current.date(bySettingHour: value, minute: 0, second: 0, of: Date())?
            .formatted(date: .omitted, time: .shortened) ?? "\(value):00"
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.title3.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func failedRow(_ recording: FailedRecording) -> some View {
        LabeledContent {
            if retrying == recording.id {
                ProgressView().controlSize(.small)
            } else {
                Button("Retry") { retry(recording) }.disabled(retrying != nil)
            }
            icon("play.circle", "Play the recording") {
                if let url = controller.failedRecordingURL(recording.id) { NSSound(contentsOf: url, byReference: false)?.play() }
            }
            icon("trash", "Delete the recording") { controller.deleteFailedRecording(recording.id) }
        } label: {
            SettingLabel(recording.reason, "\(recording.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(Int(recording.seconds.rounded())) s · \(recording.appName ?? "Unknown app")")
        }
    }

    private func retry(_ recording: FailedRecording) {
        retrying = recording.id
        retryStatus = nil
        Task {
            do {
                _ = try await controller.retrySaved(recording)
                retryStatus = "Done. The text is on the clipboard and below."
            } catch {
                retryStatus = error.localizedDescription
            }
            retrying = nil
        }
    }

    private func grouped(_ entries: [DictationEntry]) -> [(day: Date, entries: [DictationEntry])] {
        Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.createdAt) }
            .map { (day: $0.key, entries: $0.value) }
            .sorted { $0.day > $1.day }
    }

    private func row(_ entry: DictationEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if fixing == entry.id {
                TextEditor(text: $fixText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 60)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel("Corrected text")
                HStack {
                    Spacer()
                    Button("Cancel") { fixing = nil }
                    Button("Save and learn") {
                        controller.fixHistoryEntry(entry, text: fixText)
                        fixing = nil
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                Text(entry.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            if wording == entry.id {
                HStack {
                    TextField("Word to remember", text: $word, prompt: Text("A name or term, spelled your way"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(saveWord)
                    Button("Add", action: saveWord).disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Cancel") { wording = nil }
                }
            }
            if showingRaw.contains(entry.id) {
                Text("Heard: \(entry.raw)").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack(spacing: 12) {
                Text("\(entry.createdAt.formatted(date: .omitted, time: .shortened)) · \(entry.appName ?? "Unknown app") · \(entry.styleName) · \(entry.words) words")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                icon(entry.starred ? "star.fill" : "star", entry.starred ? "Unstar" : "Star") {
                    controller.setStarred(entry.id, !entry.starred)
                }
                icon("pencil", "Fix this text and learn from it") {
                    fixText = entry.text
                    fixing = entry.id
                }
                icon("character.book.closed", "Add a word to your vocabulary") {
                    word = ""
                    wording = entry.id
                }
                icon("text.magnifyingglass", "Show what was heard") {
                    if showingRaw.remove(entry.id) == nil { showingRaw.insert(entry.id) }
                }
                icon("doc.on.doc", "Copy") { controller.copy(entry.text) }
                icon("trash", "Delete") { controller.deleteHistoryEntry(entry.id) }
            }
        }
        .padding(.vertical, 2)
    }

    private func icon(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .help(label)
            .accessibilityLabel(label)
    }

    private func confirmDeleteAll() {
        let alert = NSAlert()
        alert.messageText = "Delete all dictation history?"
        alert.informativeText = "This cannot be undone."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { controller.deleteHistory() }
    }
}
