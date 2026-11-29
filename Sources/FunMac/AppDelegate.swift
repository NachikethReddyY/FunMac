import AppKit
import FunMacCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let registry = ModuleRegistry(defaults: .standard, context: AppActionContext())
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var mainWindowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        registry.register(HelloModule())
        registry.register(PokeModule())
        let model = LauncherModel(registry: registry)

        let mainWindow = MainWindowController(model: model)
        mainWindowController = mainWindow

        let panel = PanelController(model: model) {
            mainWindow.show()
        }
        panelController = panel

        statusItemController = StatusItemController { [weak panel] button in
            panel?.toggle(relativeTo: button)
        }
    }
}

/// Built-in placeholder module so the launcher has something to show.
/// It has no actions and no views yet.
@MainActor
final class HelloModule: FunModule {
    let id = "hello"
    let name = "Hello"
    let symbol = "sparkles"
    let actions: [FunAction] = []

    func start(context: ActionContext) {}
    func stop() {}
}
