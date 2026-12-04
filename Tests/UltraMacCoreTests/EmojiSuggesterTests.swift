import Testing
@testable import UltraMacCore

struct EmojiSuggesterTests {
    @Test func statusMessages() {
        #expect(EmojiSuggestions.message(for: .available) == nil)
        #expect(EmojiSuggestions.message(for: .notEnabled) == "Turn on Apple Intelligence in System Settings to get suggestions.")
        #expect(EmojiSuggestions.message(for: .notEligible) == "This Mac doesn't support Apple Intelligence.")
        #expect(EmojiSuggestions.message(for: .notReady) == "Apple Intelligence is still getting ready. Try again later.")
        #expect(EmojiSuggestions.message(for: .unsupportedSystem) == "Suggestions need macOS 26 or later.")
    }

    @Test func liveOnDeviceSuggestionWhenAvailable() async throws {
        guard #available(macOS 26.0, *), LocalModelStatus.current == .available else { return }
        #expect(EmojiSuggestions.makeDefault() != nil)
        let suggester = AppleEmojiSuggester()
        await suggester.prewarm()
        let result = try await suggester.suggest(
            for: "under the weather",
            context: EmojiSuggestionContext(related: ["🌧️ cloud with rain", "🤒 face with thermometer"],
                                            frequent: ["😂 face with tears of joy"]))
        print("[emoji suggestion] emoji=\(result.emoji) keywords=\(result.keywords)")
        #expect(!result.emoji.isEmpty || !result.keywords.isEmpty)
        let catalog = await EmojiCatalog.load(canRender: { _ in true })
        #expect(!EmojiSearchEngine(catalog: catalog).resolve(result).isEmpty)
    }
}
