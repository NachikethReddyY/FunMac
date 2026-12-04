import Foundation
import SwiftUI
import Testing
@testable import UltraMacCore

@MainActor
private final class FakeModule: FunModule {
    let id: String
    var name: String { id }
    var symbol: String { "sparkles" }
    var actions: [FunAction] = []
    var starts = 0
    var stops = 0
    private(set) var context: ActionContext?
    init(id: String) { self.id = id }
    func start(context: ActionContext) {
        self.context = context
        starts += 1
    }
    func stop() { stops += 1 }
}

@MainActor
private final class FakeHotkeys: HotkeyServing {
    private let registry = HotkeyRegistry()

    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        try registry.claim(combo, owner: owner)
    }

    func unregister(_ token: HotkeyToken) {
        registry.release(token)
    }
}

@MainActor private final class FakeOverlays: OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {}
    func hide(id: String) {}
}

@MainActor
private func makeRegistry(
    defaults: UserDefaults = UserDefaults(suiteName: UUID().uuidString)!
) -> ModuleRegistry {
    ModuleRegistry(defaults: defaults, context: AppActionContext(hotkeys: FakeHotkeys(), overlays: FakeOverlays()))
}

@Test @MainActor func testNewModuleIsDisabledByDefault() {
    let registry = makeRegistry()
    let module = FakeModule(id: "test")
    registry.register(module)
    #expect(!registry.isEnabled("test"))
    #expect(registry.all.count == 1)
    #expect(module.starts == 0)
}

@Test @MainActor func testEnableCallsStartOnce() {
    let registry = makeRegistry()
    let module = FakeModule(id: "test")
    registry.register(module)
    registry.setEnabled("test", true)
    registry.setEnabled("test", true)
    #expect(module.starts == 1)
    #expect(module.stops == 0)
}

@Test @MainActor func testEnabledStatePersistsAcrossRegistries() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let first = makeRegistry(defaults: defaults)
    first.register(FakeModule(id: "test"))
    first.setEnabled("test", true)
    let second = makeRegistry(defaults: defaults)
    let restoredModule = FakeModule(id: "test")
    second.register(restoredModule)
    #expect(second.isEnabled("test"))
    #expect(restoredModule.starts == 1)
}

@Test @MainActor func testDuplicateIdRejected() {
    let registry = makeRegistry()
    registry.register(FakeModule(id: "same"))
    registry.register(FakeModule(id: "same"))
    #expect(registry.all.count == 1)
}

@Test(arguments: [false, true]) @MainActor
func testStartReceivesInjectedServices(restoringEnabledState: Bool) throws {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    if restoringEnabledState {
        let previous = makeRegistry(defaults: defaults)
        previous.register(FakeModule(id: "test"))
        previous.setEnabled("test", true)
    }

    let hotkeys = FakeHotkeys()
    let overlays = FakeOverlays()
    let registry = ModuleRegistry(defaults: defaults, context: AppActionContext(hotkeys: hotkeys, overlays: overlays))
    let module = FakeModule(id: "test")
    registry.register(module)
    if !restoringEnabledState {
        registry.setEnabled(module.id, true)
    }

    let context = try #require(module.context)
    #expect((context.hotkeys as? FakeHotkeys) === hotkeys)
    #expect((context.overlays as? FakeOverlays) === overlays)
}
