import Testing
@testable import UltraMacCore

struct LidFoldTests {
    @Test func decodesBothLidAngleReports() {
        #expect(LidAngleSensor.decode([7, 41, 49, 0, 0][...], id: 7) == 125.85)
        #expect(LidAngleSensor.decode([1, 126, 0][...], id: 1) == 126)
        #expect(LidAngleSensor.decode([7, 41, 49][...], id: 7) == nil)
        #expect(LidAngleSensor.decode([1, 181, 0][...], id: 1) == nil)
        #expect(LidAngleSensor.decode([7, 126, 0][...], id: 1) == nil)
    }

    @Test func foldStartsBelowTheChosenViewingAngleAndClampsNearClosed() {
        #expect(LidFoldMotion.progress(forAngle: 110, openAngle: 100) == 0)
        #expect(LidFoldMotion.progress(forAngle: 98, openAngle: 100) == 0)
        #expect(LidFoldMotion.progress(forAngle: 54, openAngle: 100) == 0.5)
        #expect(LidFoldMotion.progress(forAngle: 10, openAngle: 100) == 1)
        #expect(LidFoldMotion.progress(forAngle: 0, openAngle: 100) == 1)
    }

    @Test func smoothsBothDirectionsAndKeepsTheFoldAtTheHeldAngle() {
        var motion = LidFoldMotion()
        motion.record(0.7, at: 0)
        let firstClosingFrame = motion.advance(by: 1.0 / 60)
        #expect(firstClosingFrame > 0 && firstClosingFrame < 0.1)

        for _ in 0..<180 { _ = motion.advance(by: 1.0 / 60) }
        #expect(motion.progress == 0.7)
        #expect(!motion.isFlat)

        motion.record(0.35, at: 3)
        let firstOpeningFrame = motion.advance(by: 1.0 / 60)
        #expect(firstOpeningFrame < 0.7 && firstOpeningFrame > 0.35)

        motion.record(0, at: 3.2)
        for _ in 0..<60 { _ = motion.advance(by: 1.0 / 60) }
        #expect(motion.isFlat)
    }

    @Test func fasterSensorMotionCarriesFartherWithoutDriftingWhileHeld() {
        var quick = LidFoldMotion()
        quick.record(0.3, at: 0)
        quick.record(0.5, at: 0.025)
        var slow = LidFoldMotion()
        slow.record(0.48, at: 0)
        slow.record(0.5, at: 0.10)

        #expect(quick.advance(by: 1.0 / 60) > slow.advance(by: 1.0 / 60))
        for _ in 0..<120 {
            _ = quick.advance(by: 1.0 / 60)
            _ = slow.advance(by: 1.0 / 60)
        }
        #expect(quick.progress == 0.5 && slow.progress == 0.5)
    }
}
