import Foundation
import Testing
@testable import UltraMacCore

@Test(arguments: [0, 1, 2])
func testImpactBelowThreeClicksIsNone(clicks: Int) {
    #expect(ImpactEffectPlanner.level(clicksInLastSecond: clicks) == .none)
}

@Test(arguments: [3, 5])
func testImpactFromThreeToFiveClicksIsSmall(clicks: Int) {
    #expect(ImpactEffectPlanner.level(clicksInLastSecond: clicks) == .small)
    #expect(ImpactEffectPlanner.word(clicksInLastSecond: clicks) == nil)
}

@Test(arguments: [6, 20])
func testImpactAtSixClicksOrMoreIsBig(clicks: Int) {
    #expect(ImpactEffectPlanner.level(clicksInLastSecond: clicks) == .big)
}

@Test func testImpactWordsAreDeterministic() {
    #expect(ImpactEffectPlanner.word(clicksInLastSecond: 6) == "POW!")
    #expect(ImpactEffectPlanner.word(clicksInLastSecond: 7) == "BAM!")
    #expect(ImpactEffectPlanner.word(clicksInLastSecond: 20) == "WHAM!")
    #expect(ImpactEffectPlanner.word(clicksInLastSecond: 6) == "POW!")
}

@Test func testBurstBufferKeepsOnlyTheFourNewestBursts() {
    var buffer = ImpactBurstBuffer()
    let start = ContinuousClock.now
    for id in 1...12 {
        buffer.append(ImpactBurst(id: id, position: .zero, createdAt: start, level: .small, word: nil))
        #expect(buffer.bursts.count == min(id, 4))
    }
    #expect(buffer.bursts.map(\.id) == [9, 10, 11, 12])
}

@Test func testBurstBufferRemovesExpiredBursts() {
    var buffer = ImpactBurstBuffer()
    let start = ContinuousClock.now
    buffer.append(ImpactBurst(id: 1, position: .zero, createdAt: start, level: .small, word: nil))
    buffer.append(ImpactBurst(id: 2, position: .zero, createdAt: start + .milliseconds(80), level: .big, word: "POW!"))

    buffer.removeExpired(at: start + .milliseconds(449))
    #expect(buffer.bursts.map(\.id) == [1, 2])
    buffer.removeExpired(at: start + .milliseconds(450))
    #expect(buffer.bursts.map(\.id) == [2])
    buffer.removeExpired(at: start + .milliseconds(530))
    #expect(buffer.bursts.isEmpty)
}
