import Testing
@testable import UltraMacCore

@Test func testSingleClickHasNoBoost() {
    var tracker = ClickRateTracker()
    #expect(tracker.record(at: 0) == 0)
}

@Test func testFiveClicksInOneSecondCapsBoostAt0_5() {
    var tracker = ClickRateTracker()
    var boost = 0.0
    for click in 0..<5 {
        boost = tracker.record(at: Double(click) * 0.1)
    }
    // 0.1 * (5 - 1) = 0.4, still under the cap.
    #expect(boost == 0.4)

    for click in 5..<10 {
        boost = tracker.record(at: Double(click) * 0.05)
    }
    #expect(boost == 0.5)
}

@Test func testClicksOlderThanOneSecondDropOut() {
    var tracker = ClickRateTracker()
    _ = tracker.record(at: 0)
    _ = tracker.record(at: 0.5)
    let boost = tracker.record(at: 1.6)
    #expect(boost == 0)
}

@Test func testRecentClickCountIncludesTheOneSecondBoundary() {
    var tracker = ClickRateTracker()
    #expect(tracker.clicksInLastSecond == 0)
    _ = tracker.record(at: 0)
    _ = tracker.record(at: 0.25)
    _ = tracker.record(at: 1)
    #expect(tracker.clicksInLastSecond == 3)
    _ = tracker.record(at: 1.125)
    #expect(tracker.clicksInLastSecond == 3)
    _ = tracker.record(at: 2.25)
    #expect(tracker.clicksInLastSecond == 1)
}
