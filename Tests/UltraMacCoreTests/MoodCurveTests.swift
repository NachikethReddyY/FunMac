import Testing
@testable import UltraMacCore

private func isClose(_ actual: Double, _ expected: Double) -> Bool {
    abs(actual - expected) < 1e-9
}

@Test func testMoodEndpoints() {
    #expect(isClose(MoodCurve.tapScale(mood: 0), 1.0))
    #expect(isClose(MoodCurve.tapAngle(mood: 0), 8))

    #expect(isClose(MoodCurve.tapScale(mood: 1), 1.8))
    #expect(isClose(MoodCurve.tapAngle(mood: 1), 40))
}

@Test func testMoodClampsOutOfRange() {
    #expect(isClose(MoodCurve.tapScale(mood: -3), 1.0))
    #expect(isClose(MoodCurve.tapAngle(mood: -3), 8))

    #expect(isClose(MoodCurve.tapScale(mood: 7), 1.8))
    #expect(isClose(MoodCurve.tapAngle(mood: 7), 40))
}
