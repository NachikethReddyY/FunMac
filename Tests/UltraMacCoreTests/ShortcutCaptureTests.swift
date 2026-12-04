import Testing
@testable import UltraMacCore

struct ShortcutCaptureTests {
    private let command = ShortcutCapture.commandBit
    private let option = ShortcutCapture.optionBit
    private let control = ShortcutCapture.controlBit
    private let shift = ShortcutCapture.shiftBit

    @Test func testControlOptionPMapsToPokeShortcut() {
        let result = ShortcutCapture.capture(keyCode: 35, command: false, option: true, control: true, shift: false)
        #expect(result == .combo(KeyCombo(keyCode: 35, modifiers: control | option)))
    }

    @Test func testCommandShiftIsEncodedAsCarbonMask() {
        let result = ShortcutCapture.capture(keyCode: 0, command: true, option: false, control: false, shift: true)
        #expect(result == .combo(KeyCombo(keyCode: 0, modifiers: command | shift)))
    }

    @Test func testBareKeyIsRejected() {
        let result = ShortcutCapture.capture(keyCode: 0, command: false, option: false, control: false, shift: false)
        #expect(result == .rejected)
    }

    @Test func testShiftOnlyIsRejected() {
        let result = ShortcutCapture.capture(keyCode: 0, command: false, option: false, control: false, shift: true)
        #expect(result == .rejected)
    }

    @Test func testEscapeCancelsWithOrWithoutModifiers() {
        #expect(ShortcutCapture.capture(keyCode: 53, command: false, option: false, control: false, shift: false) == .cancelled)
        #expect(ShortcutCapture.capture(keyCode: 53, command: true, option: false, control: false, shift: false) == .cancelled)
    }

    @Test func testCarbonModifiersMatchFlags() {
        #expect(ShortcutCapture.carbonModifiers(command: false, option: false, control: false, shift: false) == 0)
        #expect(ShortcutCapture.carbonModifiers(command: true, option: true, control: true, shift: true)
            == 0x0100 | 0x0800 | 0x1000 | 0x0200)
    }

    @Test func testDisplayStringUsesMacOSModifierOrder() {
        let poke = KeyCombo(keyCode: 35, modifiers: control | option)
        #expect(ShortcutCapture.displayString(for: poke) == "⌃⌥P")
        let all = KeyCombo(keyCode: 0, modifiers: command | shift | option | control)
        #expect(ShortcutCapture.displayString(for: all) == "⌃⌥⇧⌘A")
    }

    @Test func testUnknownKeyCodeFallsBackToNumber() {
        #expect(ShortcutCapture.displayString(for: KeyCombo(keyCode: 999, modifiers: command)) == "⌘Key 999")
        #expect(ShortcutCapture.keyName(for: 999) == nil)
    }
}
