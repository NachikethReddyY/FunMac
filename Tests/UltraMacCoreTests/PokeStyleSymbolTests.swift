import Testing
@testable import UltraMacCore

@Test func testEachStyleHasAnSFSymbolPreview() {
    #expect(PokeStyle.glove.symbolName == "hand.point.up.left")
    #expect(PokeStyle.hand.symbolName == "hand.point.up.left.fill")
    #expect(PokeStyle.paw.symbolName == "pawprint.fill")
    #expect(PokeStyle.arrow.symbolName == "cursorarrow")
}

@Test func testEachStyleHasATitle() {
    for style in PokeStyle.allCases {
        #expect(!style.title.isEmpty)
    }
}
