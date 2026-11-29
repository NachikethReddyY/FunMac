import Foundation
import SwiftUI

public struct KeyCombo: Hashable, Codable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

public struct FunAction {
    public let id: String
    public let title: String
    public let symbol: String
    public let defaultShortcut: KeyCombo?
    public let run: @MainActor (ActionContext) -> Void

    public init(id: String, title: String, symbol: String, defaultShortcut: KeyCombo? = nil, run: @escaping @MainActor (ActionContext) -> Void) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.defaultShortcut = defaultShortcut
        self.run = run
    }
}

@MainActor public protocol HotkeyServing {
    func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken
    func unregister(_ token: HotkeyToken)
}
@MainActor public protocol OverlayServing {
    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V)
    func hide(id: String)
}

@MainActor public protocol ActionContext {
    var hotkeys: HotkeyServing { get }
    var overlays: OverlayServing { get }
}

@MainActor
public protocol FunModule: AnyObject {
    var id: String { get }
    var name: String { get }
    var symbol: String { get }
    var actions: [FunAction] { get }
    var settingsView: AnyView? { get }
    var enabledByDefault: Bool { get }
    func start(context: ActionContext)
    func stop()
}

public extension FunModule {
    var settingsView: AnyView? { nil }
    var enabledByDefault: Bool { false }
}

@MainActor
public struct AppActionContext: ActionContext {
    public let hotkeys: HotkeyServing
    public let overlays: OverlayServing

    public init(hotkeys: HotkeyServing = HotkeyService(), overlays: OverlayServing = OverlayService()) {
        self.hotkeys = hotkeys
        self.overlays = overlays
    }
}
