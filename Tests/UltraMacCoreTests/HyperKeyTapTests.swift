import Foundation
import Testing
@testable import UltraMacCore

private let tapP: UInt16 = 35
private let tapC: UInt16 = 8
private let escapeCode: UInt16 = 53

@Test func tapAloneEmitsTheTapKey() {
    var tracker = HyperKeyTracker(tapKeyCode: escapeCode)
    #expect(tracker.handle(.hyperDown) == .swallow)
    #expect(tracker.handle(.hyperUp) == .emitTap(keyCode: escapeCode))
    #expect(!tracker.isHeld)
}

@Test func tapWithAnotherKeyDoesNotEmit() {
    var tracker = HyperKeyTracker(boundKeyCodes: [tapP], tapKeyCode: escapeCode)
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.keyDown(tapC)) == .passThroughWithFlags)
    #expect(tracker.handle(.keyUp(tapC)) == .passThroughWithFlags)
    #expect(tracker.handle(.hyperUp) == .swallow)
}

@Test func tapWithBoundKeyDoesNotEmit() {
    var tracker = HyperKeyTracker(boundKeyCodes: [tapP], tapKeyCode: escapeCode)
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.keyDown(tapP)) == .dispatch(keyCode: tapP))
    #expect(tracker.handle(.keyUp(tapP)) == .swallow)
    #expect(tracker.handle(.hyperUp) == .swallow)
}

@Test func noTapKeyMeansNothingIsEmitted() {
    var tracker = HyperKeyTracker(boundKeyCodes: [tapP])
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.hyperUp) == .swallow)
    #expect(tracker.tapKeyCode == nil)
}

@Test func anotherKeyEarlierInTheHoldCancelsTheTap() {
    var tracker = HyperKeyTracker(tapKeyCode: escapeCode)
    _ = tracker.handle(.hyperDown)
    _ = tracker.handle(.keyDown(tapC))
    _ = tracker.handle(.keyUp(tapC))
    _ = tracker.handle(.hyperDown)           // a later auto-repeat must not re-arm the tap
    #expect(tracker.handle(.hyperUp) == .swallow)
}

@Test func autoRepeatOfTheHyperKeyKeepsTheTap() {
    var tracker = HyperKeyTracker(tapKeyCode: escapeCode)
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.hyperDown) == .swallow)
    #expect(tracker.handle(.hyperUp) == .emitTap(keyCode: escapeCode))
}

@Test func modifierPressedDuringHoldCancelsTheTap() {
    var tracker = HyperKeyTracker(tapKeyCode: escapeCode)
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.flagsChanged(hyperKeyDown: true)) == .passThrough)
    #expect(tracker.handle(.hyperUp) == .swallow)
}

@Test func resetCancelsTheTap() {
    var tracker = HyperKeyTracker(tapKeyCode: escapeCode)
    _ = tracker.handle(.hyperDown)
    _ = tracker.handle(.reset)
    #expect(tracker.handle(.hyperUp) == .swallow)
}

@Test func missedReleaseRecoveredByModifierEventDoesNotEmit() {
    var tracker = HyperKeyTracker(tapKeyCode: escapeCode)
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.flagsChanged(hyperKeyDown: false)) == .passThrough)
    #expect(tracker.handle(.hyperUp) == .swallow)
}

@Test func tapEmitsEachTimeTheKeyIsTappedAlone() {
    var tracker = HyperKeyTracker(tapKeyCode: escapeCode)
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.hyperUp) == .emitTap(keyCode: escapeCode))
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.hyperUp) == .emitTap(keyCode: escapeCode))
}

@Test func tapKeyCodeCanBeChanged() {
    var tracker = HyperKeyTracker(tapKeyCode: escapeCode)
    tracker.setTapKeyCode(nil)
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.hyperUp) == .swallow)
    tracker.setTapKeyCode(48)
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.hyperUp) == .emitTap(keyCode: 48))
}

// MARK: Tap action values

@Test func tapActionKeyCodesAndNames() {
    #expect(HyperKeyTapAction.none.keyCode == nil)
    #expect(HyperKeyTapAction.capsLock.keyCode == 57)
    #expect(HyperKeyTapAction.escape.keyCode == 53)
    #expect(HyperKeyTapAction.return.keyCode == 36)
    #expect(HyperKeyTapAction.tab.keyCode == 48)
    #expect(HyperKeyTapAction.delete.keyCode == 51)

    #expect(HyperKeyTapAction.allCases.map(\.displayName) == ["Nothing", "Caps Lock", "Escape", "Return", "Tab", "Delete"])
}

@Test func tapActionDefaultsToNone() {
    #expect(HyperKeySettings().tapAction == .none)
}

// MARK: Tap action settings

private func tapDefaults() -> UserDefaults {
    let name = "HyperKeyTapTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@Test func tapActionRoundTripsForEveryChoice() {
    for action in HyperKeyTapAction.allCases {
        let defaults = tapDefaults()
        HyperKeySettings(key: .capsLock, tapAction: action).save(to: defaults)
        #expect(HyperKeySettings.load(from: defaults).tapAction == action)
    }
}

@Test func settingsSavedBeforeTapActionDecodeToNone() {
    let defaults = tapDefaults()
    defaults.set(Data(#"{"key":"capsLock","includeShift":false,"replaceWithGlyph":true}"#.utf8),
                 forKey: HyperKeySettings.defaultsKey)
    let settings = HyperKeySettings.load(from: defaults)
    #expect(settings.tapAction == .none)
    #expect(settings.key == .capsLock)
    #expect(settings.includeShift == false)
}

@Test func unknownStoredTapActionDecodesToNoneAndKeepsTheRest() {
    let defaults = tapDefaults()
    defaults.set(Data(#"{"key":"rightCommand","tapAction":"somethingNew"}"#.utf8),
                 forKey: HyperKeySettings.defaultsKey)
    let settings = HyperKeySettings.load(from: defaults)
    #expect(settings.tapAction == .none)
    #expect(settings.key == .rightCommand)
}

@Test func storedTapActionNameDecodes() {
    let defaults = tapDefaults()
    defaults.set(Data(#"{"key":"capsLock","tapAction":"return"}"#.utf8), forKey: HyperKeySettings.defaultsKey)
    #expect(HyperKeySettings.load(from: defaults).tapAction == .return)
}
