import AppKit
import SwiftUI
import Testing
@testable import FunMacCore

@MainActor
private final class FakeOverlayService: OverlayServing {
    private(set) var shownIDs: [String] = []
    private(set) var hiddenIDs: [String] = []

    func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V) {
        shownIDs.append(id)
    }

    func hide(id: String) {
        hiddenIDs.append(id)
    }
}

@MainActor
struct PokeEngineTests {
    @Test func testStartShowsOverlayAndStopHidesIt() {
        let overlays = FakeOverlayService()
        let engine = PokeEngine(overlays: overlays, settings: { PokeSettings() })

        engine.start()
        #expect(overlays.shownIDs == [PokeEngine.overlayID])
        engine.stop()
        #expect(overlays.hiddenIDs == [PokeEngine.overlayID])
    }

    @Test func testHandleClickBumpsTapCountAndIntensityWithRapidClicks() {
        let overlays = FakeOverlayService()
        let engine = PokeEngine(overlays: overlays, settings: { PokeSettings() }, clock: { 10 })

        engine.handleClick(at: CGPoint(x: 20, y: 30))
        engine.handleClick(at: CGPoint(x: 20, y: 30))

        #expect(engine.state.tapCount == 2)
        #expect(engine.state.intensity == 0.1)
    }

    @Test func testStopRemovesMonitors() {
        let engine = PokeEngine(overlays: FakeOverlayService(), settings: { PokeSettings() })
        engine.start()
        #expect(engine.isMonitoring)
        engine.stop()
        #expect(!engine.isMonitoring)
    }
}
