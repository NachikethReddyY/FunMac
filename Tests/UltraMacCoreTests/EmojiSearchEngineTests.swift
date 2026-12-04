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

    @Test func relatedHintsComeFromSingleWords() async {
        let engine = await engine()
        #expect(engine.search("rainy mood zzqx").isEmpty)
        #expect(engine.related(to: "rainy mood zzqx").contains { $0.name.contains("rain") })
        #expect(engine.related(to: "the and").isEmpty)
    }

    @Test func resolvesKnownEmojiAndKeywordMatches() async {
        let engine = await engine()
        let records = engine.resolve(EmojiSuggestion(emoji: ["not an emoji", "❤️", "❤", "😂"], keywords: ["party"]), limit: 4)
        #expect(records.first?.character == "❤️")
        #expect(Set(records.map(\.character)).count == records.count)
        #expect(records.contains { $0.character == "😂" })
        #expect(records.contains { $0.name.contains("party") || $0.keywords.contains("party") })
        #expect(engine.resolve(EmojiSuggestion(emoji: ["😀", "😂"], keywords: []), limit: 1).count == 1)
        let expanded = engine.resolve(EmojiSuggestion(emoji: [], keywords: ["end"]))
        #expect(expanded.count <= 3 && expanded.allSatisfy(\.category.isEmoji))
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
