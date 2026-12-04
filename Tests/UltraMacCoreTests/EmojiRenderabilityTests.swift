import Testing
@testable import UltraMacCore

struct EmojiRenderabilityTests {
    @Test func commonSequencesAndInvalidFlag() {
        #expect(EmojiRenderability.isSingleEmojiGlyph("😀"))
        #expect(EmojiRenderability.isSingleEmojiGlyph("🇺🇳"))
        #expect(EmojiRenderability.isSingleEmojiGlyph("👨‍👩‍👧"))
        #expect(!EmojiRenderability.isSingleEmojiGlyph("🇦🇦"))
        #expect(EmojiRenderability.hasSystemGlyph("→"))
    }
}
