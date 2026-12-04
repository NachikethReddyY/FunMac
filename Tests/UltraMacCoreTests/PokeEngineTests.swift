import AppKit
import SwiftUI
import Testing
@testable import UltraMacCore

@MainActor
final class FakeOverlayService: OverlayServing {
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
        var clicks = 0
        let engine = PokeEngine(overlays: overlays, settings: { PokeSettings() }, clock: { 10 }) {
            clicks += 1
        }

        engine.handleClick(at: CGPoint(x: 20, y: 30))
        engine.handleClick(at: CGPoint(x: 20, y: 30))

        #expect(engine.state.tapCount == 2)
        #expect(engine.state.intensity == 0.1)
        #expect(clicks == 2)
    }

    @Test func testStopRemovesMonitors() {
        let engine = PokeEngine(overlays: FakeOverlayService(), settings: { PokeSettings() })
        engine.start()
        #expect(engine.isMonitoring)
        engine.stop()
        #expect(!engine.isMonitoring)
    }

    @Test func testRapidClicksCreateImpactsAtTheirOwnPositionsWhenEnabled() {
        var settings = PokeSettings(flashes: false)
        var soundCount = 0
        let engine = PokeEngine(overlays: FakeOverlayService(), settings: { settings }, clock: { 10 }) {
            soundCount += 1
        }

        for _ in 0..<3 {
            engine.handleClick(at: .zero)
        }
        #expect(engine.state.impacts.bursts.isEmpty)

        settings.flashes = true
        let firstImpact = CGPoint(x: 10, y: 20)
        let secondImpact = CGPoint(x: 30, y: 40)
        engine.handleClick(at: firstImpact)
        engine.handleClick(at: secondImpact)

        #expect(engine.state.impacts.bursts.map(\.position) == [firstImpact, secondImpact])
        #expect(engine.state.impacts.bursts.map(\.level) == [.small, .small])
        #expect(soundCount == 5)
    }
}
