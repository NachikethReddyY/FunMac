import SwiftUI

/// The main window: a sidebar of features and the selected page.
public struct MainView: View {
    private let model: LauncherModel

    public init(model: LauncherModel) {
        self.model = model
    }

    public var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Label("All Features", systemImage: "square.grid.2x2")
                    .tag(SidebarItem.features)
                if !features.isEmpty {
                    Section("Features") {
                        ForEach(features) { row in
                            Label(row.name, systemImage: row.symbol)
                                .badge(row.isEnabled ? nil : Text("Off"))
                                .tag(SidebarItem.module(row.id))
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } detail: {
            detail
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selection: Binding<SidebarItem?> {
        Binding(
            get: { model.currentPage },
            set: { model.sidebarSelection = $0 }
        )
    }

    /// Installed features, in catalog category order.
    private var features: [HubModel.InstalledRow] {
        let order = ModuleCategory.allCases
        func rank(_ id: String) -> Int {
            order.firstIndex(of: ModuleCatalog.entry(id: id)?.category ?? .fun) ?? order.count
        }
        return model.hub.installedRows
            .enumerated()
            .sorted { (rank($0.element.id), $0.offset) < (rank($1.element.id), $1.offset) }
            .map(\.element)
    }

    @ViewBuilder
    private var detail: some View {
        switch model.currentPage {
        case .features:
            FeaturesView(model: model)
        case .module(let id):
            if let dictation = model.dictation, id == dictation.id {
                DictationFeatureView(model: model, dictation: dictation)
            } else {
                ModuleDetailView(model: model, moduleID: id)
                    .id(id)
            }
        }
    }
}
