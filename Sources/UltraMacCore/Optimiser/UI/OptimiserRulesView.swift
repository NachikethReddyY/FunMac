import AppKit
import SwiftUI

/// Settings for the optimiser: watched folders, their type rules, ignore patterns and automations.
/// Each automation's steps are edited as text (the step DSL) and checked live, so power users can type
/// `convert png | optimise | strip` directly while everyone else uses the presets.
struct OptimiserRulesView: View {
    let service: OptimiserService

    var body: some View {
        ForEach(service.settings.rules) { rule in
            FolderRuleSection(service: service, rule: rule)
        }
        if !service.settings.rules.isEmpty {
            Section {
                LabeledContent {
                    Button("Add Folder…") { Self.addFolder(to: service) }
                } label: {
                    Text("Watch another folder")
                    Text("New images that land in a watched folder are optimised.")
                }
            }
        }
    }

    static func addFolder(to service: OptimiserService) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Watch Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let rule = FolderRule(
            folderPath: url.path,
            automations: [Automation(name: "Optimise", steps: [.optimise(.nearLossless)])]
        )
        service.settings.upsert(rule)
    }
}

private struct FolderRuleSection: View {
    let service: OptimiserService
    let rule: FolderRule

    private static let kindChoices: [ImageKind] = [.png, .jpeg, .heic, .tiff, .gif, .webp, .bmp, .avif]

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { rule.isEnabled },
                set: { value in
                    var updated = rule
                    updated.isEnabled = value
                    service.settings.upsert(updated)
                }
            )) {
                Text("Watch this folder")
                Text((rule.folderPath as NSString).abbreviatingWithTildeInPath)
            }

            Picker("File types", selection: typeModeChoice) {
                Text("All except those selected").tag(TypeChoice.blacklist)
                Text("Only those selected").tag(TypeChoice.whitelist)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), alignment: .leading)], alignment: .leading, spacing: 6) {
                ForEach(Self.kindChoices, id: \.self) { kind in
                    Toggle(kind.rawValue.uppercased(), isOn: kindBinding(kind))
                        .toggleStyle(.checkbox)
                }
            }

            TextField("Ignored files", text: ignoreBinding, prompt: Text("Patterns, as in .gitignore"), axis: .vertical)
                .lineLimit(1...4)

            Stepper(value: maxBurstBinding, in: 1...500) {
                Text("Flood guard")
                Text("Past \(rule.maxFilesPerBurst) new files in 10 seconds, the rest are worked through slowly.")
            }

            ForEach(rule.automations) { automation in
                AutomationRow(service: service, rule: rule, automation: automation)
            }

            HStack {
                Menu("Add Automation") {
                    Button("Screenshots to PNG") { addAutomation(name: "Screenshots to PNG", steps: [.convert(.png), .optimise(.nearLossless)]) }
                    Button("Shrink Images") { addAutomation(name: "Shrink", steps: [.optimise(.nearLossless)]) }
                    Button("Smallest Files") { addAutomation(name: "Smallest", steps: [.optimise(.smaller)]) }
                    Button("Remove Location Data") { addAutomation(name: "Strip location", steps: [.stripMetadata]) }
                    Divider()
                    Button("Empty Automation") { addAutomation(name: "New automation", steps: []) }
                }
                .fixedSize()
                Spacer()
                Button("Process Existing Files") { service.processExisting(ruleID: rule.id) }
                    .help("Runs these automations on every file already in the folder")
                Button("Stop Watching…", role: .destructive, action: stopWatching)
            }
        } header: {
            Text(URL(fileURLWithPath: rule.folderPath).lastPathComponent)
        } footer: {
            Text("Automations run in order. The first whose filter matches a file wins.")
        }
    }

    private func stopWatching() {
        let name = URL(fileURLWithPath: rule.folderPath).lastPathComponent
        guard Confirm.destructive(
            "Stop watching “\(name)”?", "Its automations are removed. The files are not touched.", action: "Stop Watching"
        ) else { return }
        service.settings.remove(id: rule.id)
    }

    private enum TypeChoice: Hashable { case blacklist, whitelist }

    private var typeModeChoice: Binding<TypeChoice> {
        Binding(
            get: { if case .whitelist = rule.typeMode { .whitelist } else { .blacklist } },
            set: { choice in
                var updated = rule
                let kinds: Set<ImageKind>
                switch rule.typeMode {
                case .blacklist(let set), .whitelist(let set): kinds = set
                }
                updated.typeMode = choice == .whitelist ? .whitelist(kinds) : .blacklist(kinds)
                service.settings.upsert(updated)
            }
        )
    }

    private func kindBinding(_ kind: ImageKind) -> Binding<Bool> {
        Binding(
            get: {
                switch rule.typeMode {
                case .blacklist(let set), .whitelist(let set): set.contains(kind)
                }
            },
            set: { on in
                var updated = rule
                switch rule.typeMode {
                case .blacklist(var set):
                    if on { set.insert(kind) } else { set.remove(kind) }
                    updated.typeMode = .blacklist(set)
                case .whitelist(var set):
                    if on { set.insert(kind) } else { set.remove(kind) }
                    updated.typeMode = .whitelist(set)
                }
                service.settings.upsert(updated)
            }
        )
    }

    private var ignoreBinding: Binding<String> {
        Binding(
            get: { rule.ignorePatterns.joined(separator: "\n") },
            set: { text in
                var updated = rule
                updated.ignorePatterns = text.split(whereSeparator: \.isNewline).map(String.init)
                service.settings.upsert(updated)
            }
        )
    }

    private var maxBurstBinding: Binding<Int> {
        Binding(
            get: { rule.maxFilesPerBurst },
            set: { value in
                var updated = rule
                updated.maxFilesPerBurst = value
                service.settings.upsert(updated)
            }
        )
    }

    private func addAutomation(name: String, steps: [Step]) {
        var updated = rule
        updated.automations.append(Automation(name: name, steps: steps))
        service.settings.upsert(updated)
    }
}

private struct AutomationRow: View {
    let service: OptimiserService
    let rule: FolderRule
    let automation: Automation

    @State private var stepText = ""
    @State private var nameText = ""
    @State private var loaded = false

    private var parsed: Result<[Step], StepDSLError> { StepDSL.parse(stepText) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Name", text: $nameText)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .accessibilityLabel("Automation name")
                    .onSubmit(commit)
                Spacer()
                Toggle("On", isOn: Binding(
                    get: { automation.isEnabled },
                    set: { update { $0.isEnabled = $1 }($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .accessibilityLabel("\(automation.name) is on")
                Button {
                    var updated = rule
                    updated.automations.removeAll { $0.id == automation.id }
                    service.settings.upsert(updated)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help("Remove automation")
                .accessibilityLabel("Remove automation")
            }
            TextField("Steps", text: $stepText, prompt: Text("convert png | optimise near-lossless | strip"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("Automation steps")
                .onSubmit(commit)
                .onChange(of: stepText) { commit() }
            switch parsed {
            case .success(let steps):
                Text(steps.isEmpty ? "No steps, so files are left as they are." : "Runs: \(StepDSL.format(steps))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            case .failure(let error):
                Label(error.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            stepText = StepDSL.format(automation.steps)
            nameText = automation.name
        }
    }

    private func update(_ apply: @escaping (inout Automation, Bool) -> Void) -> (Bool) -> Void {
        { value in
            var updated = rule
            guard let index = updated.automations.firstIndex(where: { $0.id == automation.id }) else { return }
            apply(&updated.automations[index], value)
            service.settings.upsert(updated)
        }
    }

    /// Saves the name and, when the step text parses, the steps. Invalid text is kept on screen but not saved.
    private func commit() {
        var updated = rule
        guard let index = updated.automations.firstIndex(where: { $0.id == automation.id }) else { return }
        updated.automations[index].name = nameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Automation" : nameText
        if case .success(let steps) = parsed {
            updated.automations[index].steps = steps
        }
        service.settings.upsert(updated)
    }
}
