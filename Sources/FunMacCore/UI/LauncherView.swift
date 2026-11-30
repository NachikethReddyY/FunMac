import AppKit
import Observation
import SwiftUI

/// Shared view state for the panel and the window. Every change goes
/// through `HubModel`, which owns install, enable, run and shortcut state.
@MainActor
@Observable
public final class LauncherModel {
    /// Sidebar selection of the expanded window. Kept here because `@State`
    /// needs SwiftUI macro plugins that the Command Line Tools lack.
    public var sidebarSelection: SidebarItem?
    /// Search text on the Features page. Kept here, like the selection.
    public var featuresQuery = ""

    public let hub: HubModel
    /// Backs the "Launch FunMac at login" toggle in Settings.
    public let launchAtLogin: LaunchAtLoginModel
    /// Hyper Key's view model, if the build has it. Its feature page embeds the settings.
    public let hyperKey: HyperKeyModel?

    private let pokeModule: PokeModule?
    private let onQuit: @MainActor () -> Void

    public init(
        hub: HubModel,
        pokeModule: PokeModule? = nil,
        launchAtLogin: LaunchAtLoginModel,
        hyperKey: HyperKeyModel? = nil,
        onQuit: @escaping @MainActor () -> Void = { NSApp.terminate(nil) }
    ) {
        self.hub = hub
        self.pokeModule = pokeModule
        self.launchAtLogin = launchAtLogin
        self.hyperKey = hyperKey
        self.onQuit = onQuit
    }

    /// The shared Poke module, only while Poke is installed and enabled.
    var poke: PokeModule? {
        guard let pokeModule,
              hub.installedRows.first(where: { $0.id == pokeModule.id })?.isEnabled == true else {
            return nil
        }
        return pokeModule
    }

    func quit() { onQuit() }

    func isEnabledBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { self.hub.installedRows.first { $0.id == id }?.isEnabled ?? false },
            set: { self.hub.setEnabled(id, $0) }
        )
    }

    func settingsView(for id: String) -> AnyView? {
        hub.settingsView(moduleID: id)
    }
}

/// The compact panel shown under the menu bar icon. Installed features only.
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

            if model.hub.installedRows.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("Get features in Features")
                        .foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(model.hub.installedRows) { row in
                            ModuleTile(
                                name: row.name,
                                symbol: row.symbol,
                                isOn: model.isEnabledBinding(for: row.id),
                                actions: row.actions,
                                onRun: { actionID in model.hub.run(actionID: actionID, in: row.id) }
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
    /// The catalog of features, with Install and Open.
    case features
    /// One installed feature's detail page.
    case module(String)
    /// Launch at login and Quit.
    case settings

    /// The item to show for `selection`. A missing selection, or a feature
    /// that is no longer installed, falls back to Features.
    public static func resolved(_ selection: SidebarItem?, installedIDs: [String]) -> SidebarItem {
        guard let selection else { return .features }
        if case .module(let id) = selection, !installedIDs.contains(id) {
            return .features
        }
        return selection
    }
}

/// The expanded window: Features at the top, installed features grouped by
/// category, and Settings at the bottom of the sidebar.
public struct ExpandedView: View {
    private let model: LauncherModel

    public init(model: LauncherModel) {
        self.model = model
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: selectionBinding) {
                Section {
                    Label("Features", systemImage: "square.grid.2x2")
                        .tag(SidebarItem.features)
                }
                ForEach(ModuleCategory.allCases, id: \.self) { category in
                    let rows = installedRows(in: category)
                    if !rows.isEmpty {
                        Section(category.title) {
                            ForEach(rows) { row in
                                Label(row.name, systemImage: row.symbol)
                                    .tag(SidebarItem.module(row.id))
                            }
                        }
                    }
                }
                Section {
                    Label("Settings", systemImage: "gearshape")
                        .tag(SidebarItem.settings)
                }
            }
            // The window's title bar is transparent, so the list starts at the
            // top edge. This inset keeps the first item clear of the traffic lights.
            .contentMargins(.top, 28, for: .scrollContent)
            .navigationSplitViewColumnWidth(min: 170, ideal: 200)
        } detail: {
            detail
        }
        .onAppear {
            model.sidebarSelection = SidebarItem.resolved(
                model.sidebarSelection,
                installedIDs: model.hub.installedRows.map(\.id)
            )
        }
    }

    private var selectionBinding: Binding<SidebarItem?> {
        Binding(
            get: { model.sidebarSelection },
            set: { model.sidebarSelection = $0 }
        )
    }

    /// The installed features in `category`, in installed order.
    private func installedRows(in category: ModuleCategory) -> [HubModel.InstalledRow] {
        model.hub.installedRows.filter {
            (ModuleCatalog.entry(id: $0.id)?.category ?? .fun) == category
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch SidebarItem.resolved(model.sidebarSelection, installedIDs: model.hub.installedRows.map(\.id)) {
        case .features:
            FeaturesView(model: model)
        case .module(let id):
            ModuleDetailView(model: model, moduleID: id)
        case .settings:
            SettingsView(model: model)
        }
    }
}

/// Global settings: startup and quit. Hyper Key's settings live on its feature page.
struct SettingsView: View {
    let model: LauncherModel

    var body: some View {
        Form {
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
