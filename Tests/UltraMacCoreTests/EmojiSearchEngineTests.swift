import Testing
@testable import UltraMacCore

struct EmojiSearchEngineTests {
    private func engine() async -> EmojiSearchEngine { EmojiSearchEngine(catalog: await EmojiCatalog.load(canRender: { _ in true })) }

    @Test func expectedSearchesAndFolding() async {
        let engine = await engine()
        #expect(engine.search("lol").first?.character == "😂")
        let happy = engine.search("happy").prefix(5).map(\.character)
        #expect(happy.contains("😀") && happy.contains("😊"))
        #expect(engine.search("heart").prefix(3).contains { $0.character == "❤️" })
        #expect(engine.search("thumbs up").first?.character == "👍")
        #expect(engine.search("cats").contains { $0.character == "🐈" })
        #expect(engine.search("arrow").contains { $0.character == "→" })
        #expect(engine.search("arrow").contains { $0.character == "⬅️" })
        #expect(engine.search("euro").contains { $0.character == "€" })
        #expect(engine.search("cmd").first?.character == "⌘")
        #expect(engine.search(":)").first?.character == "🙂")
        #expect(engine.search("cafe").contains { $0.character == "☕" })
        #expect(engine.search("   ").isEmpty)
        #expect(engine.search("xyzzyqq").isEmpty)
        #expect(engine.search("arrow", category: .currency).isEmpty)
        let base = engine.search("symbol", limit: 100)
        let used = engine.search("symbol", usage: [base.last?.character ?? "": 20], limit: 100)
        #expect(base.last?.character == used.first?.character)
    }

    @Test func anAliasLeadsButDoesNotHideOtherMatches() async {
        let engine = await engine()
        let cats = engine.search("cat").map(\.character)
        #expect(cats.prefix(2) == ["🐱", "🐈"])
        #expect(cats.contains("😹"))
    }

    @Test func resolveKeepsTheModelsOrderAndShowsOnlyAFew() async {
        let engine = await engine()
        let answer = EmojiSuggestion(emoji: ["🤧", "not an emoji", "🌡", "🤒", "🤧", "😷", "🤕", "🤢", "😂"])
        #expect(engine.resolve(answer).map(\.character) == ["🤧", "🌡️", "🤒", "😷", "🤕"])
        #expect(engine.resolve(answer, limit: 1).map(\.character) == ["🤧"])
    }

    @Test func mixedCatalogSearchIsFast() async {
        let engine = await engine()
        let queries = ["happy", "lol", "thumbs up", "arrow", "euro", "cmd", ":)", "heart"]
        let start = ContinuousClock.now
        for _ in 0..<25 { for query in queries { _ = engine.search(query) } }
        // Generous: shared CI runners are slow and run suites in parallel.
        #expect(start.duration(to: .now) < .seconds(4))
    }
}
