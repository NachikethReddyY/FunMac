import Foundation
import Observation

@MainActor
@Observable
final class EmojiPanelModel {
    struct Section: Identifiable {
        let id: String
        let title: String
        let records: [EmojiRecord]
    }

    enum Suggestion: Equatable {
        case idle, thinking, unavailable(String), none, found
    }

    var query = "" {
        didSet {
            guard query != oldValue else { return }
            // The GIF model sees the query only in GIF mode, so typing in emoji
            // mode never reaches the network.
            if mode == .gifs {
                gifs?.query = query
            } else {
                reload(resetSelection: true)
                scheduleSuggestion()
            }
        }
    }
    /// The query carries over from one mode to the other.
    var mode: PickerMode = .emoji {
        didSet { if mode != oldValue { modeChanged() } }
    }
    var category: EmojiCategory? {
        didSet { if category != oldValue { reload(resetSelection: true); scheduleSuggestion() } }
    }
    var columns = 10 {
        didSet { if columns != oldValue { reload(resetSelection: false) } }
    }
    private(set) var sections: [Section] = []
    private(set) var selection = EmojiGridSelection(sectionCounts: [], columns: 10)
    private(set) var suggestion: Suggestion = .idle

    /// The app Return pastes into, when it is not Ultra Mac.
    @ObservationIgnored var pasteTarget: String?
    @ObservationIgnored let gifs: GIFPanelModel?
    @ObservationIgnored private var queryWhenLeft = ""
    @ObservationIgnored private let engine: EmojiSearchEngine
    @ObservationIgnored private let frequency: EmojiFrequencyStore
    @ObservationIgnored private let suggester: (any EmojiSuggesting)?
    @ObservationIgnored private let suggestionsEnabled: () -> Bool
    @ObservationIgnored private let modelStatus: () -> LocalModelStatus
    @ObservationIgnored private let insert: (EmojiRecord) -> Void
    @ObservationIgnored private let copy: (String) -> Void
    @ObservationIgnored let close: () -> Void
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private var suggestionTask: Task<Void, Never>?
    @ObservationIgnored private var cache: [String: Section] = [:]
    @ObservationIgnored private var cacheOrder: [String] = []
    @ObservationIgnored var focusSearch: () -> Void = {}
    @ObservationIgnored var showActions: () -> Void = {}
    /// Puts the keyboard back in the search field without selecting its text.
    @ObservationIgnored var restoreCursor: () -> Void = {}

    init(
        engine: EmojiSearchEngine,
        frequency: EmojiFrequencyStore,
        suggester: (any EmojiSuggesting)?,
        suggestionsEnabled: @escaping () -> Bool,
        modelStatus: @escaping () -> LocalModelStatus = { .current },
        insert: @escaping (EmojiRecord) -> Void,
        copy: @escaping (String) -> Void,
        close: @escaping () -> Void,
        debounce: Duration = .milliseconds(350),
        gifs: GIFPanelModel? = nil
    ) {
        self.gifs = gifs
        self.engine = engine
        self.frequency = frequency
        self.suggester = suggester
        self.suggestionsEnabled = suggestionsEnabled
        self.modelStatus = modelStatus
        self.insert = insert
        self.copy = copy
        self.close = close
        self.debounce = debounce
        reload(resetSelection: true)
    }

    /// False when the setting is off or this system has no on-device model.
    var canSuggest: Bool { suggester != nil && suggestionsEnabled() }

    var selected: EmojiRecord? {
        let records = sections.flatMap(\.records)
        return records.indices.contains(selection.index) ? records[selection.index] : nil
    }

    /// By position: one emoji can sit in two sections.
    func select(index: Int) {
        selection.select(index: index)
    }

    func perform(_ command: EmojiKeyCommand) {
        if case .showMode(let wanted) = command {
            mode = wanted
            return
        }
        if mode == .gifs, let gifs {
            switch command {
            case .showActions: showActions()
            case .focusSearch: focusSearch()
            case .escape: if !gifs.perform(command) { clearOrClose() }
            default: gifs.perform(command)
            }
            return
        }
        switch command {
        case .move(let direction): selection.move(direction)
        case .paste: if let selected { perform(.paste, on: selected) }
        case .copy: if let selected { perform(.copy, on: selected) }
        case .copyName: if let selected { perform(.copyName, on: selected) }
        case .showActions: showActions()
        case .suggest: suggestNow()
        case .focusSearch: focusSearch()
        case .cycleCategory(let backwards):
            let categories: [EmojiCategory?] = [nil] + EmojiCategory.allCases.map(Optional.some)
            let current = categories.firstIndex(of: category) ?? 0
            let next = (current + (backwards ? categories.count - 1 : 1)) % categories.count
            category = categories[next]
        case .escape: clearOrClose()
        case .showMode: break
        }
    }

    private func clearOrClose() {
        if query.isEmpty { close() } else { query = "" }
    }

    private func modeChanged() {
        switch mode {
        case .gifs:
            guard let gifs else {
                mode = .emoji
                return
            }
            queryWhenLeft = query
            suggestionTask?.cancel()
            suggestionTask = nil
            if suggestion == .thinking { suggestion = .idle }
            gifs.query = query
            gifs.activate()
        case .emoji:
            gifs?.deactivate()
            if query != queryWhenLeft {
                reload(resetSelection: true)
                scheduleSuggestion()
            } else if sections.isEmpty {
                scheduleSuggestion()
            }
        }
    }

    func perform(_ action: EmojiAction, on record: EmojiRecord) {
        switch action {
        case .paste:
            frequency.recordUse(of: record.character)
            insert(record)
        case .copy:
            frequency.recordUse(of: record.character)
            copy(record.character)
        case .copyName: copy(record.displayName)
        case .suggest: suggestNow()
        case .removeFromFrequent:
            frequency.remove(record.character)
            reload(resetSelection: false)
        }
    }

    func suggestNow() {
        guard suggestionsEnabled(), let suggester else { return }
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard modelStatus() == .available else {
            suggestion = .unavailable(EmojiSuggestions.message(for: modelStatus()) ?? "Suggestions are unavailable.")
            return
        }
        suggestionTask?.cancel()
        launchSuggestion(for: query, suggester: suggester)
    }

    func cancel() {
        suggestionTask?.cancel()
        suggestionTask = nil
        gifs?.cancel()
    }

    private func reload(resetSelection: Bool) {
        let oldIndex = selection.index
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var newSections: [Section] = []
            if category == nil {
                let used = frequency.frequent(limit: max(1, columns * 2)).compactMap { engine.catalog.record(for: $0) }
                if !used.isEmpty { newSections.append(Section(id: "frequent", title: "Frequently Used", records: used)) }
            }
            let categories = category.map { [$0] } ?? EmojiCategory.allCases
            newSections += categories.map { Section(id: $0.rawValue, title: $0.title, records: engine.catalog.records(in: $0)) }
            sections = newSections.filter { !$0.records.isEmpty }
        } else {
            let matches = engine.search(query, category: category, usage: frequency.scores)
            sections = matches.isEmpty ? [] : [Section(id: "results", title: "Results", records: matches)]
        }
        selection.relayout(sectionCounts: sections.map { $0.records.count }, columns: columns)
        selection.select(index: resetSelection ? 0 : oldIndex)
    }

    private func scheduleSuggestion() {
        suggestionTask?.cancel()
        suggestionTask = nil
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, suggestionsEnabled(), let suggester else {
            suggestion = .idle
            return
        }
        if !sections.isEmpty {
            suggestion = .idle
            return
        }
        let key = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        if let cached = cache[key] {
            install(cached)
            return
        }
        let status = modelStatus()
        guard status == .available else {
            suggestion = .unavailable(EmojiSuggestions.message(for: status) ?? "Suggestions are unavailable.")
            return
        }
        suggestion = .idle
        let delay = debounce
        suggestionTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.launchSuggestion(for: trimmed, suggester: suggester, cacheKey: key)
        }
    }

    private func launchSuggestion(for text: String, suggester: any EmojiSuggesting, cacheKey: String? = nil) {
        let key = cacheKey ?? text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        suggestionTask?.cancel()
        suggestion = .thinking
        suggestionTask = Task { [weak self] in
            do {
                await suggester.prewarm()
                let answer = try await withThrowingTaskGroup(of: EmojiSuggestion?.self) { group in
                    group.addTask { try await suggester.suggest(for: text) }
                    group.addTask {
                        try await Task.sleep(for: EmojiSuggestions.timeout)
                        return nil
                    }
                    let first = try await group.next() ?? nil
                    group.cancelAll()
                    return first
                }
                guard !Task.isCancelled, let self else { return }
                let records = answer.map { self.engine.resolve($0) } ?? []
                let section = Self.suggestedSection(records, meaning: answer?.meaning ?? "")
                self.cache[key] = section
                self.cacheOrder.removeAll { $0 == key }
                self.cacheOrder.append(key)
                if self.cacheOrder.count > 50 { self.cache[ self.cacheOrder.removeFirst() ] = nil }
                self.install(section)
            } catch {
                guard !Task.isCancelled else { return }
                self?.suggestion = .none
            }
        }
    }

    /// The title says what the model understood, so a wrong guess is visible.
    private static func suggestedSection(_ records: [EmojiRecord], meaning: String) -> Section {
        let meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        return Section(id: "suggested", title: meaning.isEmpty ? "Suggested" : "Suggested · \(meaning.prefix(60))",
                       records: records)
    }

    private func install(_ section: Section) {
        let records = section.records
        sections.removeAll { $0.id == "suggested" }
        if !records.isEmpty { sections.insert(section, at: 0) }
        suggestion = records.isEmpty ? .none : .found
        selection.relayout(sectionCounts: sections.map { $0.records.count }, columns: columns)
        if !records.isEmpty { selection.select(index: 0) }
    }
}
