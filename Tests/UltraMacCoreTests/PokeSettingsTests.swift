import Foundation
import Testing
@testable import UltraMacCore

@Test func testSettingsRoundTrip() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let settings = PokeSettings(
        style: .paw,
        colorHex: "#112233",
        size: 64,
        mood: 0.8,
        flashes: false,
        soundEnabled: false,
        volume: 0.25,
        soundChoice: .custom,
        customSoundFile: "tap.wav"
    )
    settings.save(to: defaults)
    #expect(PokeSettings.load(from: defaults) == settings)
}

@Test func testCorruptSettingsFallBackToDefaults() {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    defaults.set(Data("not json".utf8), forKey: PokeSettings.storageKey)
    #expect(PokeSettings.load(from: defaults) == PokeSettings())
}

@Test func testSizeClampedTo24_96() {
    #expect(PokeSettings(size: 10).size == 24)
    #expect(PokeSettings(size: 500).size == 96)
    #expect(PokeSettings().size == 48)

    let defaults = UserDefaults(suiteName: UUID().uuidString)!
    let json = """
    {"style":"hand","colorHex":"#FFFFFF","size":500,"mood":0.5,\
    "flashes":true,"soundEnabled":true,"volume":0.6}
    """
    defaults.set(Data(json.utf8), forKey: PokeSettings.storageKey)
    #expect(PokeSettings.load(from: defaults).size == 96)
}

@Test func testOldPokeSettingsDecodeWithDefaultSoundChoice() throws {
    let json = """
    {"style":"hand","colorHex":"#FFFFFF","size":500,"mood":-1,
    "flashes":false,"soundEnabled":false,"volume":2}
    """
    let settings = try JSONDecoder().decode(PokeSettings.self, from: Data(json.utf8))
    #expect(settings == PokeSettings(
        style: .hand, colorHex: "#FFFFFF", size: 96, mood: 0,
        flashes: false, soundEnabled: false, volume: 1, soundChoice: .pop
    ))
}
