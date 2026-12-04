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
    /// Another way to run it, shown under the title.
    public let hint: String?
    public let defaultShortcut: KeyCombo?
    /// When true, the action can run even if the module is not enabled.
    public let runsWhenDisabled: Bool
    public let run: @MainActor (ActionContext) -> Void

    public init(
        id: String,
        title: String,
        symbol: String,
        hint: String? = nil,
        defaultShortcut: KeyCombo? = nil,
        runsWhenDisabled: Bool = false,
        run: @escaping @MainActor (ActionContext) -> Void
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.hint = hint
        self.defaultShortcut = defaultShortcut
        self.runsWhenDisabled = runsWhenDisabled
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

/// What the hub holds for one action: the shortcut it should have, and whether
/// that hotkey is registered right now.
public struct ActionShortcut: Equatable {
    /// Override if set, otherwise the default; `nil` = unbound.
    public let combo: KeyCombo?
    /// True when the hub holds a live registration for `combo`.
    public let isBound: Bool

    public init(combo: KeyCombo?, isBound: Bool) {
        self.combo = combo
        self.isBound = isBound
    }
}

/// Lets a module ask the hub about its own actions' shortcuts. The hub installs
/// `resolve` when it is built; until then every query returns `nil`.
@MainActor
public final class ShortcutQuery {
    public var resolve: @MainActor (_ moduleID: String, _ actionID: String) -> ActionShortcut? = { _, _ in nil }

    public init() {}

    public func shortcut(moduleID: String, actionID: String) -> ActionShortcut? {
        resolve(moduleID, actionID)
    }
}

@MainActor public protocol ActionContext {
    var hotkeys: HotkeyServing { get }
    var overlays: OverlayServing { get }
    var shortcuts: ShortcutQuery { get }
}

/// Groups features in the Library and Features pages. Order is display order.
public enum ModuleCategory: String, CaseIterable, Codable, Sendable {
    case voice
    case keyboard
    case pointer
    case fun
    case files

    public var title: String {
        switch self {
        case .voice: "Voice"
        case .keyboard: "Keyboard"
        case .pointer: "Pointer"
        case .fun: "Fun"
        case .files: "Files"
        }
    }
}

@MainActor
public protocol FunModule: AnyObject {
    var id: String { get }
    var name: String { get }
    var symbol: String { get }
    var summary: String { get }
    var category: ModuleCategory { get }
    var actions: [FunAction] { get }
    var settingsView: AnyView? { get }
    var enabledByDefault: Bool { get }
    func start(context: ActionContext)
    func stop()
}

public extension FunModule {
    var summary: String { "" }
    var category: ModuleCategory { .fun }
    var settingsView: AnyView? { nil }
    var enabledByDefault: Bool { false }
}

@MainActor
public struct AppActionContext: ActionContext {
    public let hotkeys: HotkeyServing
    public let overlays: OverlayServing
    public let shortcuts: ShortcutQuery

    public init(
        hotkeys: HotkeyServing = HotkeyService(),
        overlays: OverlayServing = OverlayService(),
        shortcuts: ShortcutQuery = ShortcutQuery()
    ) {
        self.hotkeys = hotkeys
        self.overlays = overlays
        self.shortcuts = shortcuts
    }
}
