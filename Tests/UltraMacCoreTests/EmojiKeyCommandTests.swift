import AppKit
import Testing
@testable import UltraMacCore

struct EmojiKeyCommandTests {
    @Test func mapsNavigationAndActions() {
        #expect(EmojiKeyCommand(keyCode: 123, characters: nil, modifiers: []) == .move(.left))
        #expect(EmojiKeyCommand(keyCode: 124, characters: nil, modifiers: []) == .move(.right))
        #expect(EmojiKeyCommand(keyCode: 126, characters: nil, modifiers: []) == .move(.up))
        #expect(EmojiKeyCommand(keyCode: 125, characters: nil, modifiers: []) == .move(.down))
        #expect(EmojiKeyCommand(keyCode: 36, characters: nil, modifiers: []) == .paste)
        #expect(EmojiKeyCommand(keyCode: 76, characters: nil, modifiers: []) == .paste)
        #expect(EmojiKeyCommand(keyCode: 48, characters: nil, modifiers: []) == .cycleCategory(backwards: false))
        #expect(EmojiKeyCommand(keyCode: 48, characters: nil, modifiers: .shift) == .cycleCategory(backwards: true))
        #expect(EmojiKeyCommand(keyCode: 53, characters: nil, modifiers: []) == .escape)
    }

    @Test func mapsCommandShortcutsAndRejectsExtraModifiers() {
        #expect(EmojiKeyCommand(keyCode: 8, characters: "c", modifiers: .command) == .copy)
        #expect(EmojiKeyCommand(keyCode: 8, characters: "c", modifiers: [.command, .shift]) == .copyName)
        #expect(EmojiKeyCommand(keyCode: 40, characters: "k", modifiers: .command) == .showActions)
        #expect(EmojiKeyCommand(keyCode: 34, characters: "i", modifiers: .command) == .suggest)
        #expect(EmojiKeyCommand(keyCode: 3, characters: "f", modifiers: .command) == .focusSearch)
        #expect(EmojiKeyCommand(keyCode: 8, characters: "c", modifiers: [.command, .option]) == nil)
        #expect(EmojiKeyCommand(keyCode: 0, characters: "a", modifiers: []) == nil)
    }

    @Test func mapsModeShortcuts() {
        #expect(EmojiKeyCommand(keyCode: 18, characters: "1", modifiers: .command) == .showMode(.emoji))
        #expect(EmojiKeyCommand(keyCode: 19, characters: "2", modifiers: .command) == .showMode(.gifs))
        #expect(EmojiKeyCommand(keyCode: 19, characters: "2", modifiers: [.command, .shift]) == nil)
        #expect(EmojiKeyCommand(keyCode: 19, characters: "2", modifiers: []) == nil)
    }
}
