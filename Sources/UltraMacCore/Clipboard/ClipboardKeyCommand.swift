import AppKit

/// What a key press in the popup means. Anything that maps to nil is ordinary
/// typing and goes to the search field.
public enum ClipboardKeyCommand: Equatable, Sendable {
    case moveUp
    case moveDown
    case paste
    case pastePlain
    /// Command+1 to Command+9.
    case pasteRow(Int)
    case copy
    case togglePin
    case delete
    case focusSearch
    case cycleFilter(backwards: Bool)
    case escape

    /// Key codes of the number row, 1 to 9. Codes rather than characters, so
    /// layouts that need Shift for digits still work.
    private static let digitKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]

    public init?(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags) {
        let held = modifiers.intersection([.command, .shift, .option, .control])
        switch (keyCode, held) {
        case (126, []): self = .moveUp
        case (125, []): self = .moveDown
        case (36, []), (76, []): self = .paste
        case (36, .shift), (76, .shift): self = .pastePlain
        case (48, []): self = .cycleFilter(backwards: false)
        case (48, .shift): self = .cycleFilter(backwards: true)
        case (53, []): self = .escape
        case (51, .command): self = .delete
        case (_, .command):
            if let index = Self.digitKeyCodes.firstIndex(of: keyCode) {
                self = .pasteRow(index + 1)
                return
            }
            switch characters?.lowercased() {
            case "c": self = .copy
            case "p": self = .togglePin
            case "f": self = .focusSearch
            default: return nil
            }
        default:
            return nil
        }
    }
}
