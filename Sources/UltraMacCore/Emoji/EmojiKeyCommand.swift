import AppKit

/// What the picker searches.
public enum PickerMode: Equatable, Sendable { case emoji, gifs }

/// Keyboard commands handled by the emoji panel. Unmapped keys remain in the
/// search field.
public enum EmojiKeyCommand: Equatable, Sendable {
    case move(EmojiGridSelection.Direction)
    case paste, copy, copyName, showActions, suggest
    case cycleCategory(backwards: Bool)
    case focusSearch
    case showMode(PickerMode)
    case escape

    public init?(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags) {
        let held = modifiers.intersection([.command, .shift, .option, .control])
        switch (keyCode, held) {
        case (123, []): self = .move(.left)
        case (124, []): self = .move(.right)
        case (126, []): self = .move(.up)
        case (125, []): self = .move(.down)
        case (36, []), (76, []): self = .paste
        case (48, []): self = .cycleCategory(backwards: false)
        case (48, .shift): self = .cycleCategory(backwards: true)
        case (53, []): self = .escape
        case (_, let flags) where flags == [.command] || flags == [.command, .shift]:
            switch characters?.lowercased() {
            case "c" where held == [.command]: self = .copy
            case "c" where held == [.command, .shift]: self = .copyName
            case "k" where held == [.command]: self = .showActions
            case "i" where held == [.command]: self = .suggest
            case "f" where held == [.command]: self = .focusSearch
            case "1" where held == [.command]: self = .showMode(.emoji)
            case "2" where held == [.command]: self = .showMode(.gifs)
            default: return nil
            }
        default: return nil
        }
    }
}
