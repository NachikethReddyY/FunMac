import AppKit
import FunMacCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let cursorHider: CursorHiding
    /// One hotkey service shared by the registry and the hub, so every claim
    /// sees the others and conflicts are caught.
    private let hotkeys: HotkeyService
    private let registry: ModuleRegistry
    private let hyperKeys: HyperKeyService
    private var statusItemController: StatusItemController?
    private var panelController: PanelController?
    private var mainWindowController: MainWindowController?

    init(cursorHider: CursorHiding) {
        self.cursorHider = cursorHider
        let hotkeys = HotkeyService()
        self.hotkeys = hotkeys
        self.registry = ModuleRegistry(defaults: .standard, context: AppActionContext(hotkeys: hotkeys))
        // Hyper bindings claim their chords in the same registry as Carbon hotkeys.
        // Not allowed until the Hyper Key module starts, so nothing is applied by default.
        self.hyperKeys = HyperKeyService(
            claim: { combo, owner in try hotkeys.reserve(combo, owner: owner) },
            release: { token in hotkeys.releaseReservation(token) },
            isAllowed: false
        )
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // Undo a Hyper remap left behind by a crash. Runs before any module starts,
        // so a module that starts below applies Hyper on top of the restored keys.
        hyperKeys.recoverMappingAtLaunch()

        // Register every catalog feature so the Library can install any of them.
        // Registering does not start a module; only installed and enabled ones run.
        let modules = ModuleCatalog.all.map {
            $0.makeModule(cursorHider: cursorHider, hyperKey: hyperKeys)
        }
        for module in modules {
            registry.register(module)
        }
        let poke = modules.compactMap { $0 as? PokeModule }.first
        let hyper = modules.compactMap { $0 as? HyperKeyModule }.first

        // Hyper + P toggles Presentation Mode. The tap dispatches it; the chord is
        // claimed in the registry so Carbon hotkeys cannot take it.
        do {
            _ = try hyperKeys.bind(keyCode: 35, owner: "Poke") { [weak poke] in
                guard let poke else { return }
                poke.setPresentation(!poke.isPresentationActive)
            }
        } catch {
            // The chord is in use; Hyper + P simply does nothing.
        }

        let hub = HubModel(registry: registry, shortcutDefaults: .standard, hotkeys: hotkeys)
        let model = LauncherModel(
            hub: hub,
            pokeModule: poke,
            launchAtLogin: LaunchAtLoginModel(controller: SystemLaunchAtLogin()),
            hyperKey: hyper?.model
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

    func applicationDidBecomeActive(_ notification: Notification) {
        // Picks up an Accessibility grant made in System Settings.
        hyperKeys.refreshPermission()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hyperKeys.shutdown()
        cursorHider.show()
    }
}
