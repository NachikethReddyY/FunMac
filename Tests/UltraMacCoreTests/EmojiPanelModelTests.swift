import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct EmojiPanelModelTests {
    @Test func emptyQueryShowsFrequentlyUsedFirstOnlyForAll() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let frequency = EmojiFrequencyStore(defaults: defaults)
        frequency.recordUse(of: "😀")
        let engine = EmojiSearchEngine(catalog: catalog)
        let model = makeModel(engine: engine, frequency: frequency, suggester: nil)
        #expect(model.sections.first?.id == "frequent")
        #expect(model.sections.first?.records.first?.character == "😀")
        model.category = .smileys
        #expect(!model.sections.contains { $0.id == "frequent" })
    }

    @Test func matchingQueryDoesNotCallSuggesterAndEmptyResultDoes() async {
        let fake = FakeEmojiSuggester(answer: EmojiSuggestion(emoji: ["🌧️"]))
        let model = makeModel(suggester: fake)
        model.query = "smile"
        try? await Task.sleep(for: .milliseconds(40))
        #expect(await fake.calls == 0)

        model.query = "weatherunknown"
        await waitUntil { model.suggestion == .found }
        #expect(await fake.calls == 1)
        #expect(model.sections.first?.id == "suggested")
    }

    @Test func fastTypingCancelsAnEarlierSuggestionAndTabCyclesCategories() async {
        let fake = FakeEmojiSuggester(answer: EmojiSuggestion(emoji: ["🌧️"]))
        let model = makeModel(suggester: fake)
        model.query = "weatherunknown"
        model.query = "smile"
        try? await Task.sleep(for: .milliseconds(40))
        #expect(await fake.calls == 0)
        #expect(model.category == nil)
        model.perform(.cycleCategory(backwards: false))
        #expect(model.category == .smileys)
        model.perform(.cycleCategory(backwards: true))
        #expect(model.category == nil)
    }

    @Test func unavailableOrDisabledSuggestionsDoNotCallModel() async {
        let fake = FakeEmojiSuggester(answer: EmojiSuggestion(emoji: []))
        let unavailable = makeModel(suggester: fake, status: .notReady)
        unavailable.query = "weatherunknown"
        #expect(unavailable.suggestion == .unavailable("Apple Intelligence is still getting ready. Try again later."))
        let disabled = makeModel(suggester: fake, enabled: false)
        disabled.query = "weatherunknown"
        try? await Task.sleep(for: .milliseconds(30))
        #expect(await fake.calls == 0)
    }

    @Test func failedSuggestionBecomesNoneAndSuggestNowWorksWithMatches() async {
        let fake = FakeEmojiSuggester(answer: EmojiSuggestion(emoji: []), shouldThrow: true)
        let model = makeModel(suggester: fake)
        model.query = "weatherunknown"
        await waitUntil { model.suggestion == .none }
        #expect(await fake.calls == 1)

        model.query = "smile"
        model.suggestNow()
        await waitUntil { await fake.calls >= 2 }
    }

    @Test func pasteRecordsUseAndEscapeClearsThenCloses() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let frequency = EmojiFrequencyStore(defaults: defaults)
        var inserted: EmojiRecord?
        var closed = 0
        let model = EmojiPanelModel(
            engine: EmojiSearchEngine(catalog: catalog), frequency: frequency, suggester: nil,
            suggestionsEnabled: { true }, insert: { inserted = $0 }, copy: { _ in }, close: { closed += 1 }
        )
        model.query = "smile"
        model.perform(.paste)
        #expect(inserted?.character == "😀")
        #expect(frequency.frequent(limit: 1) == ["😀"])
        model.perform(.escape)
        #expect(model.query.isEmpty)
        model.perform(.escape)
        #expect(closed == 1)
    }

    @Test func aNewQuerySelectsTheFirstResultAndRepeatsSelectByPosition() {
        let frequency = EmojiFrequencyStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
        frequency.recordUse(of: "😀")
        let model = makeModel(frequency: frequency, suggester: nil)
        // 😀 is in Frequently Used and again in Smileys.
        model.select(index: 1)
        #expect(model.selection.index == 1)
        #expect(model.selected?.character == "😀")
        model.query = "face"
        #expect(model.selection.index == 0)
    }

    @Test func suggestionsKeepTheirOrderSelectTheBestAndSayWhatWasUnderstood() async {
        let fake = FakeEmojiSuggester(answer: EmojiSuggestion(emoji: ["😊", "😀"], meaning: "Feeling glad."))
        let model = makeModel(suggester: fake)
        model.query = "weatherunknown"
        await waitUntil { model.suggestion == .found }
        #expect(model.sections.first?.title == "Suggested · Feeling glad")
        #expect(model.sections.first?.records.map(\.character) == ["😊", "😀"])
        #expect(model.selected?.character == "😊")
    }

    @Test func typingInEmojiModeNeverReachesTheGIFProvider() async {
        let rig = GIFRig()
        let model = makeModel(suggester: nil, gifs: rig.model())
        model.query = "smile"
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.built == 0)
        #expect(await rig.provider.calls.isEmpty)
        #expect(model.gifs?.query == "")

        model.perform(.showMode(.gifs))
        await waitUntil { model.gifs?.phase == .loaded }
        model.perform(.showMode(.emoji))
        model.query = "face"
        try? await Task.sleep(for: .milliseconds(30))
        #expect(await rig.provider.calls == ["smile/1"])
        #expect(model.gifs?.query == "smile")
        #expect(model.selected?.character == "😀")
    }

    @Test func theQueryCarriesAcrossModesAndSwitchingBackAsksNothingNew() async {
        let rig = GIFRig()
        let fake = FakeEmojiSuggester(answer: EmojiSuggestion(emoji: ["🌧️"]))
        let model = makeModel(suggester: fake, gifs: rig.model())
        model.perform(.showMode(.gifs))
        model.query = "weatherunknown"
        await waitUntil { model.gifs?.phase == .loaded }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(await fake.calls == 0)

        model.perform(.showMode(.emoji))
        await waitUntil { model.suggestion == .found }
        model.perform(.showMode(.gifs))
        model.perform(.showMode(.emoji))
        model.perform(.showMode(.gifs))
        try? await Task.sleep(for: .milliseconds(30))
        #expect(await rig.provider.calls == ["weatherunknown/1"])
        #expect(rig.built == 1)
    }

    @Test func gifModeKeepsEscapeAndFocusAndIgnoresEmojiCommands() async {
        let rig = GIFRig()
        let fake = FakeEmojiSuggester(answer: EmojiSuggestion(emoji: []))
        var closed = 0
        var focused = 0
        var menus = 0
        let model = makeModel(suggester: fake, gifs: rig.model(), close: { closed += 1 })
        model.focusSearch = { focused += 1 }
        model.showActions = { menus += 1 }
        model.perform(.showMode(.gifs))
        model.query = "cat"
        model.perform(.cycleCategory(backwards: false))
        model.perform(.suggest)
        model.perform(.focusSearch)
        model.perform(.showActions)
        #expect(model.category == nil)
        #expect(focused == 1)
        #expect(menus == 1)
        model.perform(.escape)
        #expect(model.query.isEmpty)
        #expect(model.gifs?.query == "")
        #expect(closed == 0)
        model.perform(.escape)
        #expect(closed == 1)
        #expect(await fake.calls == 0)
    }

    @Test func withoutAGIFModelThePickerStaysOnEmoji() {
        let model = makeModel(suggester: nil)
        model.perform(.showMode(.gifs))
        #expect(model.mode == .emoji)
    }

    private var catalog: EmojiCatalog {
        EmojiCatalog(records: [
            EmojiRecord(character: "😀", category: .smileys, name: "grinning face", aliases: ["smile"], order: 0),
            EmojiRecord(character: "😊", category: .smileys, name: "smiling face", order: 1),
            EmojiRecord(character: "🌧️", category: .travel, name: "cloud with rain", aliases: ["weather"], order: 2),
            EmojiRecord(character: "→", category: .arrows, name: "rightwards arrow", order: 3),
        ])
    }

    private func makeModel(
        engine: EmojiSearchEngine? = nil,
        frequency: EmojiFrequencyStore? = nil,
        suggester: (any EmojiSuggesting)?,
        enabled: Bool = true,
        status: LocalModelStatus = .available,
        gifs: GIFPanelModel? = nil,
        close: @escaping () -> Void = {}
    ) -> EmojiPanelModel {
        EmojiPanelModel(
            engine: engine ?? EmojiSearchEngine(catalog: catalog),
            frequency: frequency ?? EmojiFrequencyStore(defaults: UserDefaults(suiteName: UUID().uuidString)!),
            suggester: suggester,
            suggestionsEnabled: { enabled },
            modelStatus: { status }, insert: { _ in }, copy: { _ in }, close: close, debounce: .zero,
            gifs: gifs
        )
    }

    private func waitUntil(_ condition: @MainActor () async -> Bool) async {
        for _ in 0..<100 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

private actor FakeEmojiSuggester: EmojiSuggesting {
    private let answer: EmojiSuggestion
    private let shouldThrow: Bool
    private(set) var calls = 0

    init(answer: EmojiSuggestion, shouldThrow: Bool = false) {
        self.answer = answer
        self.shouldThrow = shouldThrow
    }

    func prewarm() async {}
    func suggest(for query: String) async throws -> EmojiSuggestion {
        calls += 1
        if shouldThrow { throw TestError.failed }
        return answer
    }

    private enum TestError: Error { case failed }
}
