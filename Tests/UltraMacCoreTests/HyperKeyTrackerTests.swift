import Testing
@testable import UltraMacCore

private let p: UInt16 = 35
private let c: UInt16 = 8

@Test func hyperDownThenBoundKeyDispatchesAndSwallows() {
    var tracker = HyperKeyTracker(boundKeyCodes: [p])
    #expect(tracker.handle(.hyperDown) == .swallow)
    #expect(tracker.handle(.keyDown(p)) == .dispatch(keyCode: p))
    #expect(tracker.handle(.keyUp(p)) == .swallow)
}

@Test func autoRepeatOfBoundKeyDoesNotDispatchAgain() {
    var tracker = HyperKeyTracker(boundKeyCodes: [p])
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.keyDown(p)) == .dispatch(keyCode: p))
    #expect(tracker.handle(.keyDown(p)) == .swallow)
}

@Test func unboundKeyPassesThroughWithFlags() {
    var tracker = HyperKeyTracker(boundKeyCodes: [p])
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.keyDown(c)) == .passThroughWithFlags)
    #expect(tracker.handle(.keyUp(c)) == .passThroughWithFlags)
}

@Test func keysWithoutHyperHeldPassThroughUnchanged() {
    var tracker = HyperKeyTracker(boundKeyCodes: [p])
    #expect(tracker.handle(.keyDown(p)) == .passThrough)
    #expect(tracker.handle(.keyUp(p)) == .passThrough)
    #expect(tracker.handle(.keyDown(c)) == .passThrough)
    #expect(tracker.swallowedKeys.isEmpty)
}

@Test func keyUpStillSwallowedAfterHyperReleased() {
    var tracker = HyperKeyTracker(boundKeyCodes: [p])
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.keyDown(p)) == .dispatch(keyCode: p))
    #expect(tracker.handle(.hyperUp) == .swallow)
    #expect(tracker.handle(.keyUp(p)) == .swallow)
    #expect(tracker.swallowedKeys.isEmpty)
}

@Test func resetClearsHeldState() {
    var tracker = HyperKeyTracker(boundKeyCodes: [p])
    _ = tracker.handle(.hyperDown)
    _ = tracker.handle(.keyDown(p))
    #expect(tracker.handle(.reset) == .passThrough)
    #expect(!tracker.isHeld)
    #expect(tracker.swallowedKeys.isEmpty)
    #expect(tracker.handle(.keyDown(p)) == .passThrough)
}

@Test func flagsChangedClearsHeldWhenTriggerIsUp() {
    var tracker = HyperKeyTracker(boundKeyCodes: [p])
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.flagsChanged(hyperKeyDown: true)) == .passThrough)
    #expect(tracker.isHeld)
    #expect(tracker.handle(.flagsChanged(hyperKeyDown: false)) == .passThrough)
    #expect(!tracker.isHeld)
}

@Test func noHeldStateMeansNoChange() {
    var tracker = HyperKeyTracker()
    #expect(tracker.handle(.flagsChanged(hyperKeyDown: false)) == .passThrough)
    #expect(tracker.handle(.reset) == .passThrough)
    #expect(tracker == HyperKeyTracker())
}

@Test func boundKeysCanBeReplaced() {
    var tracker = HyperKeyTracker(boundKeyCodes: [p])
    tracker.setBoundKeyCodes([c])
    _ = tracker.handle(.hyperDown)
    #expect(tracker.handle(.keyDown(p)) == .passThroughWithFlags)
    #expect(tracker.handle(.keyDown(c)) == .dispatch(keyCode: c))
}
