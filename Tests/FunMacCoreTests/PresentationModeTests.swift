import CoreGraphics
import Foundation
import Testing
@testable import FunMacCore

private final class FakeEventTapper: EventTapping {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var handler: ((CGEventType, CGPoint) -> Bool)?
    var startError: Error?

    func start(handler: @escaping (CGEventType, CGPoint) -> Bool) throws {
        startCount += 1
        if let startError { throw startError }
        self.handler = handler
    }

    func stop() {
        stopCount += 1
        handler = nil
    }

    @discardableResult
    func deliver(_ type: CGEventType, at point: CGPoint = .zero) -> Bool {
        handler?(type, point) ?? false
    }
}

private final class FakeClock {
    var now: TimeInterval = 1_000
}

private func makeMode(
    tapper: FakeEventTapper,
    trusted: Bool = true,
    maxDuration: TimeInterval = 4 * 3600,
    clock: FakeClock = FakeClock(),
    isExempt: @escaping (CGPoint) -> Bool = { _ in false },
    onClick: @escaping (CGPoint) -> Void = { _ in }
) -> PresentationMode {
    PresentationMode(
        tapper: tapper,
        trusted: { trusted },
        maxDuration: maxDuration,
        now: { clock.now },
        isExempt: isExempt,
        onClick: onClick
    )
}

@Test func testEnableThrowsWithoutAccessibility() {
    let tapper = FakeEventTapper()
    let mode = makeMode(tapper: tapper, trusted: false)

    #expect {
        try mode.enable()
    } throws: { error in
        error as? PresentationError == .accessibilityNotGranted
    }

    #expect(!mode.isEnabled)
    #expect(tapper.startCount == 0)
    #expect(!mode.hasFailsafeTimer)
}

@Test func testSwallowsMouseDownUpDraggedButNotKeyboardOrMove() throws {
    let tapper = FakeEventTapper()
    let mode = makeMode(tapper: tapper)
    try mode.enable()

    let mouseEvents: [CGEventType] = [
        .leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged,
    ]
    for type in mouseEvents {
        #expect(tapper.deliver(type, at: CGPoint(x: 200, y: 200)), "\(type) should be swallowed")
    }

    let passThroughEvents: [CGEventType] = [.keyDown, .keyUp, .mouseMoved, .scrollWheel]
    for type in passThroughEvents {
        #expect(!tapper.deliver(type, at: CGPoint(x: 200, y: 200)), "\(type) should pass through")
    }
}

@Test func testExemptClickPassesThroughAndIsNotSwallowed() throws {
    let tapper = FakeEventTapper()
    var clickCount = 0
    let mode = makeMode(tapper: tapper, isExempt: { _ in true }, onClick: { _ in clickCount += 1 })
    try mode.enable()

    #expect(!tapper.deliver(.leftMouseDown, at: CGPoint(x: 10, y: 890)))
    #expect(!tapper.deliver(.leftMouseUp, at: CGPoint(x: 10, y: 890)))
    #expect(clickCount == 0, "the global monitor already sees exempt clicks")
}

@Test func testSwallowedClickStillForwardsToOnClick() throws {
    let tapper = FakeEventTapper()
    var clicks: [CGPoint] = []
    let mode = makeMode(tapper: tapper, onClick: { clicks.append($0) })
    try mode.enable()

    let point = CGPoint(x: 300, y: 400)
    #expect(tapper.deliver(.leftMouseDown, at: point))
    #expect(clicks == [point])

    #expect(tapper.deliver(.leftMouseUp, at: point))
    #expect(tapper.deliver(.leftMouseDragged, at: point))
    #expect(clicks == [point], "only mouse-down produces a tap")

    #expect(tapper.deliver(.rightMouseDown, at: point))
    #expect(clicks == [point, point])
}

@Test func testAutoDisablesAfterMaxDuration() throws {
    let clock = FakeClock()
    let tapper = FakeEventTapper()
    let mode = makeMode(tapper: tapper, maxDuration: 60, clock: clock)
    try mode.enable()

    #expect(mode.isEnabled)
    #expect(mode.hasFailsafeTimer)

    clock.now += 59
    mode.checkExpiry()
    #expect(mode.isEnabled)

    clock.now += 1
    mode.checkExpiry()
    #expect(!mode.isEnabled)
    #expect(!mode.hasFailsafeTimer)
    #expect(tapper.stopCount == 1)
    #expect(!tapper.deliver(.leftMouseDown, at: .zero))
}

@Test func testTapDisabledBySystemTriggersReenableOrDisable() throws {
    let tapper = FakeEventTapper()
    let mode = makeMode(tapper: tapper)
    try mode.enable()
    #expect(tapper.startCount == 1)

    #expect(!tapper.deliver(.tapDisabledByTimeout))
    #expect(mode.isEnabled)
    #expect(tapper.startCount == 2, "first disable re-enables the tap")

    #expect(!tapper.deliver(.tapDisabledByUserInput))
    #expect(!mode.isEnabled)
    #expect(tapper.stopCount == 1, "second disable turns presentation mode off")
    #expect(tapper.startCount == 2)
}

@Test func testDisableStopsTapAndFailsafeTimer() throws {
    let tapper = FakeEventTapper()
    let mode = makeMode(tapper: tapper)
    try mode.enable()

    mode.disable()
    #expect(!mode.isEnabled)
    #expect(!mode.hasFailsafeTimer)
    #expect(tapper.stopCount == 1)
    #expect(!tapper.deliver(.leftMouseDown, at: .zero))
}

@Test func testEnableWhileEnabledDoesNotStartTapTwice() throws {
    let tapper = FakeEventTapper()
    let mode = makeMode(tapper: tapper)
    try mode.enable()
    try mode.enable()

    #expect(mode.isEnabled)
    #expect(tapper.startCount == 1)
}

@Test func testTapStartFailureLeavesModeDisabled() {
    let tapper = FakeEventTapper()
    tapper.startError = CGEventTapperError.tapCreationFailed
    let mode = makeMode(tapper: tapper)

    #expect {
        try mode.enable()
    } throws: { error in
        error as? CGEventTapperError == .tapCreationFailed
    }

    #expect(!mode.isEnabled)
    #expect(!mode.hasFailsafeTimer)
}

@Test func testDeinitStopsTap() throws {
    let tapper = FakeEventTapper()
    var mode: PresentationMode? = makeMode(tapper: tapper)
    try mode?.enable()
    #expect(mode?.isEnabled == true)

    mode = nil
    #expect(tapper.stopCount == 1, "an enabled mode must not outlive its owner")
}

@Test func testQuartzPointFlipsToAppKitCoordinates() {
    // CGEvent reports y downward from the top of the main display; AppKit
    // reports y upward from the bottom.
    let converted = CGEventTapper.appKitPoint(
        quartzPoint: CGPoint(x: 120, y: 30),
        primaryScreenMaxY: 900
    )
    #expect(converted == CGPoint(x: 120, y: 870))
}
