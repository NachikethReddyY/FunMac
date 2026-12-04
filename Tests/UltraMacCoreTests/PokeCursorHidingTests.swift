import Testing
@testable import UltraMacCore

@MainActor
private final class FakeCursorHider: CursorHiding {
    private(set) var hides = 0
    private(set) var shows = 0
    func hide() { hides += 1 }
    func show() { shows += 1 }
}

@MainActor
struct PokeCursorHidingTests {
    @Test func testStartHidesRealCursorAndStopRestoresIt() {
        let hider = FakeCursorHider()
        let engine = PokeEngine(overlays: FakeOverlayService(), settings: { PokeSettings() }, cursorHider: hider, onClick: {})

        engine.start()
        #expect(hider.hides == 1)
        #expect(hider.shows == 0)
        engine.stop()
        #expect(hider.shows == 1)
    }

    @Test func testStartingTwiceDoesNotHideTwice() {
        let hider = FakeCursorHider()
        let engine = PokeEngine(overlays: FakeOverlayService(), settings: { PokeSettings() }, cursorHider: hider, onClick: {})

        engine.start()
        engine.start()
        #expect(hider.hides == 1)
        engine.stop()
    }
}
