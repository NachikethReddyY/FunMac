import CoreGraphics
import Carbon.HIToolbox
import Testing
@testable import UltraMacCore

@Test func flagsIncludeShiftWhenRequested() {
    let withShift = HyperChord.flags(includeShift: true)
    #expect(withShift.contains([.maskControl, .maskAlternate, .maskShift, .maskCommand]))

    let withoutShift = HyperChord.flags(includeShift: false)
    #expect(withoutShift.contains([.maskControl, .maskAlternate, .maskCommand]))
    #expect(!withoutShift.contains(.maskShift))
}

@Test func carbonModifiersMatchFlags() {
    #expect(HyperChord.carbonModifiers(includeShift: true)
        == UInt32(controlKey | optionKey | shiftKey | cmdKey))
    #expect(HyperChord.carbonModifiers(includeShift: false)
        == UInt32(controlKey | optionKey | cmdKey))
}

@Test func glyphIsSymbolsOrStarDependingOnToggle() {
    #expect(HyperChord.glyph(replaceWithGlyph: true, includeShift: true) == "✦")
    #expect(HyperChord.glyph(replaceWithGlyph: true, includeShift: false) == "✦")
    #expect(HyperChord.glyph(replaceWithGlyph: false, includeShift: true) == "⌃⌥⇧⌘")
    #expect(HyperChord.glyph(replaceWithGlyph: false, includeShift: false) == "⌃⌥⌘")
}

@Test func labelReplacesChordOnlyWhenHyperIsSetAndToggleOn() {
    let on = HyperKeySettings(key: .capsLock, includeShift: true, replaceWithGlyph: true)
    #expect(HyperChord.label("⌃⌥⇧⌘P", settings: on) == "✦P")

    let off = HyperKeySettings(key: .capsLock, includeShift: true, replaceWithGlyph: false)
    #expect(HyperChord.label("⌃⌥⇧⌘P", settings: off) == "⌃⌥⇧⌘P")

    let noHyper = HyperKeySettings(key: nil, includeShift: true, replaceWithGlyph: true)
    #expect(HyperChord.label("⌃⌥⇧⌘P", settings: noHyper) == "⌃⌥⇧⌘P")
}

@Test func labelReplacesNoShiftChordOnlyWhenShiftIsOff() {
    let noShift = HyperKeySettings(key: .capsLock, includeShift: false, replaceWithGlyph: true)
    #expect(HyperChord.label("⌃⌥⌘C", settings: noShift) == "✦C")

    let withShift = HyperKeySettings(key: .capsLock, includeShift: true, replaceWithGlyph: true)
    #expect(HyperChord.label("⌃⌥⌘C", settings: withShift) == "⌃⌥⌘C")
}

@Test func labelLeavesOtherShortcutsAlone() {
    let on = HyperKeySettings(key: .capsLock, includeShift: true, replaceWithGlyph: true)
    #expect(HyperChord.label("⌃⌥P", settings: on) == "⌃⌥P")
}
