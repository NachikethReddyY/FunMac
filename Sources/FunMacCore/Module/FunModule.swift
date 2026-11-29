import Foundation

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

@MainActor public protocol HotkeyServing {}
@MainActor public protocol OverlayServing {}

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
    func start(context: ActionContext)
    func stop()
}

@MainActor
struct EmptyActionContext: ActionContext {
    let hotkeys: HotkeyServing = EmptyHotkeyService()
    let overlays: OverlayServing = EmptyOverlayService()
}

@MainActor private struct EmptyHotkeyService: HotkeyServing {}
@MainActor private struct EmptyOverlayService: OverlayServing {}
