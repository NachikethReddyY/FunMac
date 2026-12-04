import Foundation
import Testing
@testable import UltraMacCore

@Test func testHexRoundTripIsStable() {
    let hex = "#1A2B3C"
    let rgb = PokeColorHex.parse(hex)
    #expect(PokeColorHex.format(rgb) == hex)
}

@Test func testEveryChannelValueRoundTrips() {
    for value in 0...255 {
        let hex = String(format: "#%02X%02X%02X", value, 255 - value, value)
        #expect(PokeColorHex.format(PokeColorHex.parse(hex)) == hex)
    }
}

@Test func testLowercaseAndMissingHashAreNormalised() {
    #expect(PokeColorHex.format(PokeColorHex.parse("ff8800")) == "#FF8800")
    #expect(PokeColorHex.format(PokeColorHex.parse("  #ff8800 \n")) == "#FF8800")
}

@Test func testInvalidHexFallsBackToWhite() {
    #expect(PokeColorHex.parse("") == .white)
    #expect(PokeColorHex.parse("#12345") == .white)
    #expect(PokeColorHex.parse("#1234567") == .white)
    #expect(PokeColorHex.parse("#GGGGGG") == .white)
    #expect(PokeColorHex.parse("+ABCDE") == .white)
    #expect(PokeColorHex.parse("not a colour") == .white)
    #expect(PokeColorHex.format(PokeColorHex.parse("nope")) == "#FFFFFF")
}

@Test func testFormatClampsAndRoundsComponents() {
    let rgb = PokeColorHex.RGB(red: 1.7, green: -0.2, blue: 0.5)
    #expect(PokeColorHex.format(rgb) == "#FF0080")
}

@Test func testDefaultSettingsColourIsOrangeAndParsesCleanly() {
    #expect(PokeSettings().colorHex == "#FF9500")
    #expect(PokeColorHex.format(PokeColorHex.parse(PokeSettings().colorHex)) == "#FF9500")
}
