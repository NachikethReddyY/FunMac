import SwiftUI

/// The Hyper Key feature. Installing and enabling it in the registry applies
/// the saved remap; disabling it restores the original keys and keeps the choice.
///
/// Its settings page shows the same controls as the Keyboard page.
@MainActor
public final class HyperKeyModule: FunModule {
    public let id = ModuleCatalog.hyperID
    public let name = "Hyper Key"
    public let symbol = "keyboard"
    public let summary = "Turn one key into ⌃⌥⇧⌘ for shortcuts"
    public let category: ModuleCategory = .keyboard
    public let actions: [FunAction] = []
    /// The view model the settings page and the Keyboard page both use.
    public let model: HyperKeyModel
    private let service: HyperKeyService

    public init(service: HyperKeyService) {
        self.service = service
        self.model = HyperKeyModel(service: service)
    }

    public var settingsView: AnyView? {
        AnyView(HyperKeySettingsView(model: model))
    }

    /// Hyper is applied only between `start` and `stop`, which the registry calls
    /// only while the feature is installed and enabled.
    public func start(context: ActionContext) {
        service.setAllowed(true)
    }

    /// Restores the original keys. The chosen key is kept for the next start.
    public func stop() {
        service.setAllowed(false)
    }
}
