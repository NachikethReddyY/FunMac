import AppKit
import Observation
import SwiftUI

/// Shared view state over `ModuleRegistry`. The registry is not observable,
/// so every change goes through here and refreshes `entries`.
@MainActor
@Observable
public final class LauncherModel {
    public struct Entry: Identifiable, Equatable {
        public let id: String
        public let name: String
        public let symbol: String
        public let isEnabled: Bool
    }

    public private(set) var entries: [Entry] = []
    /// Sidebar selection of the expanded window. Kept here because `@State`
    /// needs SwiftUI macro plugins that the Command Line Tools lack.
    public var sidebarSelection: SidebarItem?

    /// Backs the "Launch FunMac at login" toggle in Settings.
    public let launchAtLogin: LaunchAtLoginModel

    private let registry: ModuleRegistry
    private let pokeModule: PokeModule?
    private let onQuit: @MainActor () -> Void

    public init(
        registry: ModuleRegistry,
        pokeModule: PokeModule? = nil,
        launchAtLogin: LaunchAtLoginModel,
        onQuit: @escaping @MainActor () -> Void = { NSApp.terminate(nil) }
    ) {
        self.registry = registry
        self.pokeModule = pokeModule
        self.launchAtLogin = launchAtLogin
        self.onQuit = onQuit
        reload()
    }

    /// The shared Poke module, only while Poke is enabled. Reads `entries`,
    /// so the panel updates when the Poke tile is switched.
    var poke: PokeModule? {
        guard let pokeModule, entries.first(where: { $0.id == pokeModule.id })?.isEnabled == true else {
            return nil
        }
        return pokeModule
    }

    func quit() { onQuit() }

    public var enabledEntries: [Entry] {
        entries.filter(\.isEnabled)
    }

    public func setEnabled(_ id: String, _ on: Bool) {
        registry.setEnabled(id, on)
        reload()
    }

    public func isEnabledBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { self.entries.first { $0.id == id }?.isEnabled ?? false },
            set: { self.setEnabled(id, $0) }
        )
    }

    func settingsView(for id: String) -> AnyView? {
        registry.all.first { $0.id == id }?.settingsView
    }

    private func reload() {
        entries = registry.all.map { module in
            Entry(
                id: module.id,
                name: module.name,
                symbol: module.symbol,
                isEnabled: registry.isEnabled(module.id)
            )
        }
    }
}

/// The compact panel shown under the menu bar icon.
public struct LauncherView: View {
    private let model: LauncherModel
    private let onExpand: () -> Void
    private let columns = [GridItem(.adaptive(minimum: 88), spacing: 10)]

    /// The panel's fixed size. `PanelController` uses it for placement too.
    public static let panelSize = CGSize(width: 320, height: 500)

    public init(model: LauncherModel, onExpand: @escaping () -> Void) {
        self.model = model
        self.onExpand = onExpand
    }

    public var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("FunMac")
                    .font(.headline)
                Spacer()
                Button(action: onExpand) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.borderless)
                .help("Open FunMac window")
                .accessibilityLabel("Open FunMac window")
                Button(action: model.quit) {
                    Label("Quit FunMac", systemImage: "power")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help("Quit FunMac")
                .accessibilityLabel("Quit FunMac")
            }

            if let poke = model.poke {
                PokeControlsView(poke: poke)
                Divider()
            }

            if model.entries.isEmpty {
                Spacer()
                Text("No modules installed")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(model.entries) { entry in
                            ModuleTile(
                                name: entry.name,
                                symbol: entry.symbol,
                                isOn: model.isEnabledBinding(for: entry.id)
                            )
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Sidebar selection in the expanded window.
public enum SidebarItem: Hashable {
    case module(String)
    case settings
}

/// The expanded window's content: enabled modules and Settings in a sidebar.
public struct ExpandedView: View {
    private let model: LauncherModel

    public init(model: LauncherModel) {
        self.model = model
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: selectionBinding) {
                Section("Modules") {
                    ForEach(model.enabledEntries) { entry in
                        Label(entry.name, systemImage: entry.symbol)
                            .tag(SidebarItem.module(entry.id))
                    }
                }
                Section {
                    Label("Settings", systemImage: "gearshape")
                        .tag(SidebarItem.settings)
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 200)
        } detail: {
            detail
        }
        .onAppear {
            if model.sidebarSelection == nil {
                model.sidebarSelection = model.enabledEntries.first.map { .module($0.id) } ?? .settings
            }
        }
    }

    private var selectionBinding: Binding<SidebarItem?> {
        Binding(
            get: { model.sidebarSelection },
            set: { model.sidebarSelection = $0 }
        )
    }

    @ViewBuilder
    private var detail: some View {
        switch model.sidebarSelection {
        case .module(let id):
            if let entry = model.entries.first(where: { $0.id == id && $0.isEnabled }) {
                if let settings = model.settingsView(for: id) {
                    settings.navigationTitle(entry.name)
                } else {
                    ContentUnavailableView(
                        entry.name,
                        systemImage: entry.symbol,
                        description: Text("This module has no full view yet.")
                    )
                }
            } else {
                ContentUnavailableView(
                    "Module unavailable",
                    systemImage: "questionmark.circle",
                    description: Text("It was disabled. Pick another item in the sidebar.")
                )
            }
        case .settings:
            SettingsView(model: model)
        case nil:
            ContentUnavailableView(
                "No modules enabled",
                systemImage: "sparkles",
                description: Text("Turn a module on in Settings.")
            )
        }
    }
}

/// Lists every registered module with its enable switch.
struct SettingsView: View {
    let model: LauncherModel

    var body: some View {
        Form {
            Section("Modules") {
                if model.entries.isEmpty {
                    Text("No modules installed").foregroundStyle(.secondary)
                }
                ForEach(model.entries) { entry in
                    Toggle(isOn: model.isEnabledBinding(for: entry.id)) {
                        Label(entry.name, systemImage: entry.symbol)
                    }
                }
            }
            Section("Startup") {
                Toggle(isOn: Binding(
                    get: { model.launchAtLogin.isEnabled },
                    set: { model.launchAtLogin.setEnabled($0) }
                )) {
                    Text("Launch FunMac at login")
                }
                if let hint = model.launchAtLogin.hint {
                    Text(hint).font(.caption).foregroundStyle(.secondary)
                }
                if let error = model.launchAtLogin.errorMessage {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            Section {
                Button(action: model.quit) {
                    Label("Quit FunMac", systemImage: "power")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }
}
