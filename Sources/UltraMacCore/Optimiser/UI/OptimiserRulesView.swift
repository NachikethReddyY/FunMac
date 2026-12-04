import AppKit
import SwiftUI

/// Settings for the optimiser: watched folders, their type rules, ignore patterns and automations.
/// Each automation's steps are edited as text (the step DSL) and checked live, so power users can type
/// `convert png | optimise | strip` directly while everyone else uses the presets.
struct OptimiserRulesView: View {
    let service: OptimiserService

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if service.settings.rules.isEmpty {
                Text("No folders yet. Add one and the optimiser will watch it for new images.")
                    .foregroundStyle(.secondary)
            }
            ForEach(service.settings.rules) { rule in
                FolderRuleSection(service: service, rule: rule)
            }
            Button {
                addFolder()
            } label: {
                Label("Add folder…", systemImage: "folder.badge.plus")
            }
        }
    }

    private func addFolder() {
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
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Toggle("Watch this folder", isOn: binding { $0.isEnabled = $1 }(rule.isEnabled))
                    Spacer()
                    Button("Process existing") { service.processExisting(ruleID: rule.id) }
                        .help("Optimise every file already in this folder, using the automations below")
                    Button(role: .destructive) {
                        service.settings.remove(id: rule.id)
                    } label: {
                        Label("Stop watching", systemImage: "trash")
                    }
                }

                Picker("Images", selection: typeModeChoice) {
                    Text("All, except the ticked types").tag(TypeChoice.blacklist)
                    Text("Only the ticked types").tag(TypeChoice.whitelist)
                }
                .pickerStyle(.segmented)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(Self.kindChoices, id: \.self) { kind in
                        Toggle(kind.rawValue.uppercased(), isOn: kindBinding(kind))
                            .toggleStyle(.checkbox)
                    }
                }

                TextField("Ignore patterns, one per line (gitignore style)", text: ignoreBinding, axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)

                Stepper(value: maxBurstBinding, in: 1...500) {
                    Text("Flood guard: at most \(rule.maxFilesPerBurst) new files in \(10) seconds")
                }

                Divider()
                Text("Automations, run in order. The first one whose filter matches a file wins.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ForEach(rule.automations) { automation in
                    AutomationRow(service: service, rule: rule, automation: automation)
                }
                HStack {
                    Menu("Add automation") {
                        Button("Screenshots to PNG") { addAutomation(name: "Screenshots to PNG", steps: [.convert(.png), .optimise(.nearLossless)]) }
                        Button("Shrink images") { addAutomation(name: "Shrink", steps: [.optimise(.nearLossless)]) }
                        Button("Smallest files") { addAutomation(name: "Smallest", steps: [.optimise(.smaller)]) }
                        Button("Remove location data") { addAutomation(name: "Strip location", steps: [.stripMetadata]) }
                        Button("Empty automation") { addAutomation(name: "New automation", steps: []) }
                    }
                    .fixedSize()
                    Spacer()
                }
            }
            .padding(4)
        } label: {
            Text(URL(fileURLWithPath: rule.folderPath).lastPathComponent)
                .font(.headline)
                .help(rule.folderPath)
        }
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

    private func binding(_ apply: @escaping (inout FolderRule, Bool) -> Void) -> (Bool) -> Binding<Bool> {
        { _ in
            Binding(
                get: { rule.isEnabled },
                set: { value in
                    var updated = rule
                    apply(&updated, value)
                    service.settings.upsert(updated)
                }
            )
        }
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
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)
                    .onSubmit(commit)
                Toggle("On", isOn: Binding(
                    get: { automation.isEnabled },
                    set: { update { $0.isEnabled = $1 }($0) }
                ))
                .toggleStyle(.switch)
                Spacer()
                Button(role: .destructive) {
                    var updated = rule
                    updated.automations.removeAll { $0.id == automation.id }
                    service.settings.upsert(updated)
                } label: {
                    Image(systemName: "minus.circle")
                }
                .accessibilityLabel("Remove automation")
            }
            TextField("Steps, e.g. convert png | optimise near-lossless | strip", text: $stepText)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
                .onSubmit(commit)
                .onChange(of: stepText) { commit() }
            switch parsed {
            case .success(let steps):
                Text(steps.isEmpty ? "No steps: files are left as they are." : "Runs: \(StepDSL.format(steps))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .failure(let error):
                Label(error.message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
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
