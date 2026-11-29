import Testing
@testable import FunMacCore

@Test func testZeroOrNegativeVolumeDoesNotPlay() {
    #expect(PokeSound.shouldPlay(volume: 0) == false)
    #expect(PokeSound.shouldPlay(volume: -0.3) == false)
    #expect(PokeSound.shouldPlay(volume: .nan) == false)
}

@Test func testPositiveVolumePlays() {
    #expect(PokeSound.shouldPlay(volume: 0.01))
    #expect(PokeSound.shouldPlay(volume: 2))
}

@Test func testBuiltInSoundNameIsPop() {
    #expect(PokeSound.systemSoundName == "Pop")
}
