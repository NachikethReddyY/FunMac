import AppKit
import Testing
@testable import UltraMacCore

struct WritingKeyCommandTests {
    private func command(_ keyCode: UInt16, _ characters: String? = nil,
                         _ modifiers: NSEvent.ModifierFlags = [],
                         _ mode: WritingPanelModel.Mode = .check) -> WritingKeyCommand? {
        WritingKeyCommand(keyCode: keyCode, characters: characters, modifiers: modifiers, mode: mode)
    }

    @Test(arguments: [WritingPanelModel.Mode.check, .rewrite])
    func sharedKeys(mode: WritingPanelModel.Mode) {
        #expect(command(36, "\r", [], mode) == .commit)
        #expect(command(76, "\u{3}", .numericPad, mode) == .commit)
        #expect(command(53, "\u{1B}", [], mode) == .close)
        #expect(command(8, "c", .command, mode) == .copy)
        #expect(command(18, "1", .command, mode) == .showCheck)
        #expect(command(19, "2", .command, mode) == .showRewrite)
        #expect(command(125, nil, [.function, .numericPad], mode) == .nextIssue)
        #expect(command(48, "\t", [], mode) == .nextIssue)
        #expect(command(126, nil, [.function, .numericPad], mode) == .previousIssue)
        #expect(command(48, "\u{19}", .shift, mode) == .previousIssue)
    }

    @Test func checkModeNumbersApplySuggestionsAndOptionCommandFFixesAll() {
        for number in 1...5 {
            #expect(command(18, "\(number)") == .applySuggestion(number))
        }
        #expect(command(22, "6") == nil)
        #expect(command(29, "0") == nil)
        #expect(command(3, "f", [.command, .option]) == .fixAll)
    }

    @Test func rewriteModeNumbersChooseTones() {
        for number in 1...6 {
            #expect(command(18, "\(number)", [], .rewrite) == .chooseTone(number))
        }
        #expect(command(26, "7", [], .rewrite) == nil)
        #expect(command(3, "f", [.command, .option], .rewrite) == nil)
    }

    @Test func modifiedNumbersAreNotSuggestionsOrTones() {
        for mode in [WritingPanelModel.Mode.check, .rewrite] {
            #expect(command(20, "3", .command, mode) == nil)
            #expect(command(18, "1", .option, mode) == nil)
            #expect(command(18, "1", .control, mode) == nil)
            #expect(command(18, "1", .shift, mode) == nil)
        }
    }

    @Test func otherKeysAreLeftAlone() {
        #expect(command(0, "a") == nil)
        #expect(command(3, "f", .command) == nil)
        #expect(command(8, "c") == nil)
        #expect(command(36, "\r", .command) == nil)
        #expect(command(49, nil) == nil)
    }
}
