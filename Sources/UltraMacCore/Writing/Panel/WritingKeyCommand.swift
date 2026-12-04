import AppKit

/// Keyboard commands of the Spelling & Grammar panel, which has no text field.
enum WritingKeyCommand: Equatable {
    case commit, copy, close, showCheck, showRewrite, nextIssue, previousIssue, applySuggestion(Int), fixAll
    case chooseTone(Int)

    init?(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags, mode: WritingPanelModel.Mode) {
        let held = modifiers.intersection([.command, .shift, .option, .control])
        let key = characters?.lowercased()
        switch (keyCode, held) {
        case (36, []), (76, []): self = .commit
        case (53, []): self = .close
        case (125, []), (48, []): self = .nextIssue
        case (126, []), (48, .shift): self = .previousIssue
        case (_, .command):
            switch key {
            case "c": self = .copy
            case "1": self = .showCheck
            case "2": self = .showRewrite
            default: return nil
            }
        case (_, [.command, .option]):
            guard key == "f", mode == .check else { return nil }
            self = .fixAll
        case (_, []):
            guard let key, key.count == 1, let number = Int(key) else { return nil }
            switch mode {
            case .check:
                guard (1...WritingLimits.maxSuggestions).contains(number) else { return nil }
                self = .applySuggestion(number)
            case .rewrite:
                guard (1...RewriteTone.allCases.count).contains(number) else { return nil }
                self = .chooseTone(number)
            }
        default: return nil
        }
    }
}
