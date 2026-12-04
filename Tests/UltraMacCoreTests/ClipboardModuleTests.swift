import Carbon
import Foundation
import SwiftUI
import Testing
@testable import UltraMacCore

/// A pasteboard with nothing on it, so the module's watcher never records.
@MainActor
private final class IdlePasteboard: PasteboardReading {
    var changeCount: Int { 0 }
    var types: [String] { [] }
    var sourceAppBundleID: String? { nil }
    var sourceAppName: String? { nil }
    func string(forType type: String) -> String? { nil }
    func data(forType type: String) -> Data? { nil }
    func fileURLs() -> [URL] { [] }
    func pastedImage() -> PastedImage? { nil }
}

@MainActor
private final class NoHotkeys: HotkeyServing {
    struct Unused: Error {}
    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        throw Unused()
    }
    func unregister(_ token: HotkeyToken) {}
}

@MainActor
private final class NoOverlays: OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {}
    func hide(id: String) {}
}

@MainActor
struct ClipboardModuleTests {
    private func tempStore() throws -> ClipboardStore {
        try ClipboardStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("module-tests-\(UUID().uuidString)", isDirectory: true))
    }

    private func context() -> AppActionContext {
        AppActionContext(hotkeys: NoHotkeys(), overlays: NoOverlays(), shortcuts: ShortcutQuery())
    }

    // MARK: catalog

    @Test func testCatalogContainsClipboardEntry() {
        let entry = ModuleCatalog.entry(id: ModuleCatalog.clipboardID)
        #expect(entry != nil)
        #expect(entry?.name == "Clipboard History")
        #expect(ModuleCatalog.all.contains { $0.id == ModuleCatalog.clipboardID })
    }

    @Test func testCatalogIDsStayUnique() {
        let ids = ModuleCatalog.all.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func testClipboardIsEnabledByDefault() {
        #expect(ModuleCatalog.clipboard.enabledByDefault)
    }

    @Test func testCatalogEntryBuildsAClipboardModule() throws {
        let module = ModuleCatalog.clipboard.makeModule(clipboard: try tempStore())
        #expect(module.id == ClipboardModule.moduleID)
        #expect(module.enabledByDefault)
    }

    // MARK: action

    @Test func testOpenActionDefaultsToCommandShiftV() throws {
        let module = ClipboardModule(store: try tempStore(), pasteboard: IdlePasteboard())
        let action = try #require(module.actions.first { $0.id == ClipboardModule.openActionID })
        let expected = KeyCombo(keyCode: 9, modifiers: UInt32(cmdKey | shiftKey))
        #expect(action.defaultShortcut == expected)
    }

    @Test func testModuleHasExactlyOneAction() throws {
        let module = ClipboardModule(store: try tempStore(), pasteboard: IdlePasteboard())
        #expect(module.actions.count == 1)
    }

    // MARK: lifecycle

    @Test func testStartBeginsWatchingAndStopEndsIt() throws {
        let module = ClipboardModule(store: try tempStore(), pasteboard: IdlePasteboard())
        #expect(!module.isWatching)
        module.start(context: context())
        #expect(module.isWatching)
        module.stop()
        #expect(!module.isWatching)
    }

    @Test func testStopWithoutStartIsSafe() throws {
        let module = ClipboardModule(store: try tempStore(), pasteboard: IdlePasteboard())
        module.stop()
        #expect(!module.isWatching)
    }
}
