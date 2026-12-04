import Testing
@testable import UltraMacCore

@Test func testVolumeClampsToUnitRange() {
    #expect(PokeSettingsRules.volume(-1) == 0)
    #expect(PokeSettingsRules.volume(0.4) == 0.4)
    #expect(PokeSettingsRules.volume(3) == 1)
    #expect(PokeSettingsRules.volume(.nan) == 0)
}

@Test func testSizeClampsToSliderRange() {
    #expect(PokeSettingsRules.size(0) == 24)
    #expect(PokeSettingsRules.size(60) == 60)
    #expect(PokeSettingsRules.size(200) == 96)
}

@Test func testMoodClampsToUnitRange() {
    #expect(PokeSettingsRules.mood(-0.5) == 0)
    #expect(PokeSettingsRules.mood(0.75) == 0.75)
    #expect(PokeSettingsRules.mood(9) == 1)
}
