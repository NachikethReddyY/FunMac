import AppKit
import Testing
@testable import UltraMacCore

@MainActor
private final class NoHotkeys: HotkeyServing {
    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        HotkeyToken(combo: combo)
    }

    func unregister(_ token: HotkeyToken) {}
}

@MainActor
struct StatusMenuTests {
    private func model() -> LauncherModel {
        let suite = "StatusMenuTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let registry = ModuleRegistry(defaults: defaults, context: AppActionContext(hotkeys: NoHotkeys()))
        let hub = HubModel(registry: registry, hotkeys: NoHotkeys())
        return LauncherModel(hub: hub, launchAtLogin: LaunchAtLoginModel(controller: FakeLaunchAtLogin()), defaults: defaults)
    }

    @Test func testMenuAlwaysEndsWithOpenSettingsAndQuit() {
        let menu = StatusMenu(model: model())
        let titles = menu.items(includingAppItems: true).map(\.title)
        #expect(titles.suffix(3) == ["Open Ultra Mac", "Settings…", "Quit Ultra Mac"])
    }

    @Test func testDockMenuLeavesOutWhatTheDockAlreadyOffers() {
        let titles = StatusMenu(model: model()).dockMenu().items.map(\.title)
        #expect(!titles.contains("Quit Ultra Mac"))
        #expect(titles.contains("Features"))
    }

    @Test func testSettingsAndOpenCallTheApp() {
        let model = model()
        var pane: SettingsPane?
        var opened = false
        model.showSettings = { pane = $0 }
        model.showWindow = { _ in opened = true }
        let items = StatusMenu(model: model).items(includingAppItems: true).compactMap { $0 as? ActionMenuItem }
        items.first { $0.title == "Settings…" }?.choose()
        items.first { $0.title == "Open Ultra Mac" }?.choose()
        #expect(pane == .general)
        #expect(opened)
    }

    @Test func testNoSeparatorAtEitherEnd() {
        let items = StatusMenu(model: model()).items(includingAppItems: true)
        #expect(items.first?.isSeparatorItem == false)
        #expect(items.last?.isSeparatorItem == false)
        #expect(!zip(items, items.dropFirst()).contains { $0.isSeparatorItem && $1.isSeparatorItem })
    }

    @Test func testShortcutsBecomeMenuKeys() {
        let controlOption = ShortcutCapture.controlBit | ShortcutCapture.optionBit
        let z = MenuKey(KeyCombo(keyCode: 6, modifiers: controlOption))
        #expect(z?.equivalent == "z")
        #expect(z?.modifiers == [.control, .option])
        #expect(MenuKey(KeyCombo(keyCode: 49, modifiers: ShortcutCapture.commandBit))?.equivalent == " ")
        #expect(MenuKey(KeyCombo(keyCode: 122, modifiers: ShortcutCapture.commandBit))?.equivalent == String(UnicodeScalar(NSF1FunctionKey).map(Character.init)!))
        #expect(MenuKey(KeyCombo(keyCode: 999, modifiers: 0)) == nil)
    }

    @Test func testMenuBarVisibilityIsRememberedAndReported() {
        let model = model()
        var reported: [Bool] = []
        model.onMenuBarVisibilityChange = { reported.append($0) }
        #expect(model.showsInMenuBar)
        model.showsInMenuBar = false
        model.showsInMenuBar = false
        #expect(reported == [false])
    }
}
