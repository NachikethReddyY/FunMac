import Foundation
import SwiftUI
import Testing
@testable import FunMacCore

@MainActor
private final class FakeModule: FunModule {
    let id: String
    var name: String { id }
    var symbol: String { "sparkles" }
    var actions: [FunAction] = []
    var starts = 0
    var stops = 0
    init(id: String) { self.id = id }
    func start(context: ActionContext) { starts += 1 }
    func stop() { stops += 1 }
}

@MainActor private struct EmptyHotkeys: HotkeyServing {}
@MainActor private struct EmptyOverlays: OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {}
    func hide(id: String) {}
}

@MainActor
private struct FakeContext: ActionContext {
    let hotkeys: HotkeyServing = EmptyHotkeys()
    let overlays: OverlayServing = EmptyOverlays()
}

@Test @MainActor func testNewModuleIsDisabledByDefault() {
    let registry = ModuleRegistry(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    let module = FakeModule(id: "test")
    registry.register(module)
    #expect(!registry.isEnabled("test"))
    #expect(registry.all.count == 1)
}

@Test @MainActor func testEnableCallsStartOnce() {
    let registry = ModuleRegistry(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    let module = FakeModule(id: "test")
    registry.register(module)
    registry.setEnabled("test", true)
    registry.setEnabled("test", true)
    #expect(module.starts == 1)
    #expect(module.stops == 0)
}

@Test @MainActor func testEnabledStatePersistsAcrossRegistries() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let first = ModuleRegistry(defaults: defaults)
    first.register(FakeModule(id: "test"))
    first.setEnabled("test", true)
    let second = ModuleRegistry(defaults: defaults)
    second.register(FakeModule(id: "test"))
    #expect(second.isEnabled("test"))
}

@Test @MainActor func testDuplicateIdRejected() {
    let registry = ModuleRegistry(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    registry.register(FakeModule(id: "same"))
    registry.register(FakeModule(id: "same"))
    #expect(registry.all.count == 1)
}
