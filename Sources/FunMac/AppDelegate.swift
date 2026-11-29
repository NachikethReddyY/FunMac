import AppKit
import FunMacCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let registry = ModuleRegistry(defaults: .standard, context: AppActionContext())
    private let cursorHider: CursorHiding
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var mainWindowController: MainWindowController?

    init(cursorHider: CursorHiding) {
        self.cursorHider = cursorHider
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        registry.register(HelloModule())
        let poke = PokeModule(cursorHider: cursorHider)
        registry.register(poke)
        let model = LauncherModel(
            registry: registry,
            pokeModule: poke,
            launchAtLogin: LaunchAtLoginModel(controller: SystemLaunchAtLogin())
        ) { [weak self] in
            self?.cursorHider.show()
            NSApp.terminate(nil)
        }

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

    func applicationWillTerminate(_ notification: Notification) {
        cursorHider.show()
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
