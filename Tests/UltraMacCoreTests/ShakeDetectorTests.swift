import Foundation
import Testing
@testable import UltraMacCore

struct ShakeDetectorTests {
    @Test func testQuickZigzagIsAShake() {
        var detector = ShakeDetector()
        var shaken = false
        // Four big swings, 0.1 s apart: three turning points, all quick.
        for (index, x) in [0, 120, 0, 120, 0, 120].enumerated() {
            shaken = detector.add(x: CGFloat(x), at: Double(index) * 0.1) || shaken
        }
        #expect(shaken)
    }

    @Test func testGentleDragIsNotAShake() {
        var detector = ShakeDetector()
        var shaken = false
        for step in 0..<60 {
            // Small steps back and forth: never a swing of 60 points.
            let x: CGFloat = step % 2 == 0 ? 0 : 20
            shaken = detector.add(x: x, at: Double(step) * 0.03) || shaken
        }
        #expect(!shaken)
    }

    @Test func testOneLongMoveIsNotAShake() {
        var detector = ShakeDetector()
        var shaken = false
        for step in 0...20 {
            shaken = detector.add(x: CGFloat(step) * 30, at: Double(step) * 0.02) || shaken
        }
        #expect(!shaken)
    }

    @Test func testSlowZigzagIsNotAShake() {
        var detector = ShakeDetector()
        var shaken = false
        // The same swings, but spread over several seconds: outside the window.
        for (index, x) in [0, 120, 0, 120, 0, 120].enumerated() {
            shaken = detector.add(x: CGFloat(x), at: Double(index) * 1.5) || shaken
        }
        #expect(!shaken)
    }

    @Test func testResetForgetsEarlierSwings() {
        var detector = ShakeDetector()
        _ = detector.add(x: 0, at: 0)
        _ = detector.add(x: 120, at: 0.1)
        _ = detector.add(x: 0, at: 0.2)
        detector.reset()
        let shakenAfterReset = detector.add(x: 120, at: 0.3)
        #expect(!shakenAfterReset)
    }
}
