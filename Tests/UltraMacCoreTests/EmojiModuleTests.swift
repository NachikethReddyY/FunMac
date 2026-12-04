import AppKit
import Foundation
import Carbon
import SwiftUI
import Testing
@testable import UltraMacCore

@MainActor
struct EmojiModuleTests {
    @Test func identityAndActionShortcut() {
        let module = EmojiModule(defaults: UserDefaults(suiteName: UUID().uuidString)!, suggester: nil)
        #expect(module.id == "emoji")
        #expect(module.category == .keyboard)
        #expect(!module.enabledByDefault)
        #expect(module.actions.first?.id == "emoji.open")
        #expect(module.actions.first?.defaultShortcut == KeyCombo(keyCode: 47, modifiers: UInt32(controlKey | optionKey)))
    }

    @Test func defaultShortcutsDoNotClash() {
        let combos = ModuleCatalog.all.flatMap { $0.factory(ModuleEnvironment()).actions.compactMap(\.defaultShortcut) }
        #expect(Set(combos).count == combos.count)
    }

    @Test func searchGIFsIsASecondActionWithNoDefaultShortcut() {
        let module = EmojiModule(defaults: UserDefaults(suiteName: UUID().uuidString)!, suggester: nil)
        #expect(module.actions.map(\.id) == ["emoji.open", "emoji.gifs"])
        #expect(module.actions.last?.title == "Search GIFs")
        #expect(module.actions.last?.defaultShortcut == EmojiModule.defaultGIFShortcut)
        #expect(module.summary.contains("KLIPY with your own free key"))
        #expect(ModuleCatalog.emoji.summary == module.summary)
    }

    @Test func startAndStopClearTemporaryGIFs() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("emoji-module-tests-\(UUID().uuidString)", isDirectory: true)
        let pasteboard = NSPasteboard(name: .init("emoji-module-tests-\(UUID().uuidString)"))
        defer {
            pasteboard.releaseGlobally()
            try? FileManager.default.removeItem(at: directory)
        }
        let module = EmojiModule(
            defaults: UserDefaults(suiteName: UUID().uuidString)!, inserter: nil, suggester: nil,
            gifPaster: SystemGIFPaster(pasteboard: pasteboard, directory: directory)
        )
        let file = directory.appendingPathComponent("old.gif")
        func leaveAFile() throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("GIF89a".utf8).write(to: file)
        }
        try leaveAFile()
        module.start(context: TestActionContext())
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try leaveAFile()
        module.stop()
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func startAndStopAreIdempotent() {
        let module = EmojiModule(defaults: UserDefaults(suiteName: UUID().uuidString)!, suggester: nil)
        let context = TestActionContext()
        module.start(context: context)
        module.start(context: context)
        module.stop()
        module.stop()
    }
}

@MainActor
private final class TestActionContext: ActionContext {
    let hotkeys: HotkeyServing = TestHotkeys()
    let overlays: OverlayServing = TestOverlays()
    let shortcuts = ShortcutQuery()
}

@MainActor
private final class TestHotkeys: HotkeyServing {
    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken {
        HotkeyToken(combo: combo)
    }
    func unregister(_ token: HotkeyToken) {}
}

@MainActor
private final class TestOverlays: OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {}
    func hide(id: String) {}

    @Test func pickerIsAFreeStandingOverlay() {
        let panel = EmojiPanelController.makeOverlayPanel()
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.styleMask.contains(.titled))
        #expect(panel.collectionBehavior.contains([.canJoinAllSpaces, .fullScreenAuxiliary]))
        #expect(!panel.hidesOnDeactivate)
        #expect(panel.canBecomeKey)
    }
}
