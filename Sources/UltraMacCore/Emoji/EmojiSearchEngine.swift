import Foundation

public struct EmojiSearchEngine: Sendable {
    public let catalog: EmojiCatalog
    private let indexed: [IndexedRecord]
    private static let foldedAliases = Dictionary(
        uniqueKeysWithValues: EmojiAliases.table.map { (fold($0.key), $0.value) }
    )

    private struct IndexedRecord: Sendable {
        let record: EmojiRecord
        let name: String
        let nameWords: [String]
        let nameWordSet: Set<String>
        let keywords: [String]
        let keywordSet: Set<String>
        let aliases: [String]
        let aliasSet: Set<String>
        /// Every searchable term as one C string, to reject non-matches cheaply.
        let haystack: ContiguousArray<CChar>
    }

    public init(catalog: EmojiCatalog) {
        self.catalog = catalog
        indexed = catalog.records.map { record in
            let name = Self.fold(record.name)
            let words = name.split(whereSeparator: \.isWhitespace).map(String.init)
            let keywords = record.keywords.map(Self.fold)
            let aliases = record.aliases.map(Self.fold)
            return IndexedRecord(record: record, name: name, nameWords: words, nameWordSet: Set(words),
                                 keywords: keywords, keywordSet: Set(keywords),
                                 aliases: aliases, aliasSet: Set(aliases),
                                 haystack: ([name] + keywords + aliases).joined(separator: "\n").utf8CString)
        }
    }

    public func search(_ query: String, category: EmojiCategory? = nil,
                       usage: [String: Double] = [:], limit: Int = 600) -> [EmojiRecord] {
        guard limit > 0 else { return [] }
        let folded = Self.fold(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !folded.isEmpty else { return [] }

        let aliasPriority: [EmojiRecord]
        if let aliases = Self.foldedAliases[folded] {
            aliasPriority = aliases.compactMap { catalog.record(for: $0) }
                .filter { category == nil || $0.category == category }
        } else {
            aliasPriority = []
        }
        if aliasPriority.isEmpty, let record = catalog.record(for: query), category == nil || record.category == category {
            return [record]
        }

        let tokens = folded.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return [] }
        // A token can only score if it, or its singular, appears in some term.
        let needles = tokens.map { token in ([token] + Self.stems(of: token)).map(\.utf8CString) }
        var ranked: [(EmojiRecord, Double)] = []
        for item in indexed {
            guard category == nil || item.record.category == category,
                  needles.allSatisfy({ forms in forms.contains { Self.contains(item.haystack, $0) } })
            else { continue }
            var total = 0.0
            var allMatch = true
            for (index, token) in tokens.enumerated() {
                let tokenScore = Self.score(token: token, fullQuery: folded,
                                            isFirstToken: index == tokens.startIndex, item: item)
                guard tokenScore > 0 else { allMatch = false; break }
                total += tokenScore
            }
            guard allMatch else { continue }
            total += min(max(usage[item.record.character] ?? 0, 0), 20) * 10
            ranked.append((item.record, total))
        }
        ranked.sort { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            if lhs.0.category.isEmoji != rhs.0.category.isEmoji { return lhs.0.category.isEmoji }
            return lhs.0.order < rhs.0.order
        }
        var results = Array(aliasPriority.prefix(limit))
        var seen = Set(results.map { $0.id })
        for (record, _) in ranked {
            guard results.count < limit else { break }
            if seen.insert(record.id).inserted { results.append(record) }
        }
        return results
    }

    public func resolve(_ suggestion: EmojiSuggestion, limit: Int = 12) -> [EmojiRecord] {
        guard limit > 0 else { return [] }
        var seen = Set<String>()
        var result: [EmojiRecord] = []
        for candidate in suggestion.emoji {
            guard let record = catalog.record(for: candidate), seen.insert(record.id).inserted else { continue }
            result.append(record)
            if result.count == limit { return result }
        }
        // A few emoji per search word: a word like "end" also matches many
        // unrelated symbols.
        for word in suggestion.keywords {
            let matches = search(word).lazy.filter(\.category.isEmoji).prefix(3)
            for record in matches where seen.insert(record.id).inserted {
                result.append(record)
                if result.count == limit { return result }
            }
        }
        return result
    }

    private static func score(token: String, fullQuery: String, isFirstToken: Bool, item: IndexedRecord) -> Double {
        if isFirstToken && item.name == fullQuery { return 1000 }
        if isFirstToken && item.name.hasPrefix(fullQuery) { return 800 }
        if item.aliasSet.contains(token) { return 900 }
        if item.nameWordSet.contains(token) { return 600 }
        if item.keywordSet.contains(token) { return 500 }
        if item.aliases.contains(where: { $0.hasPrefix(token) }) { return 450 }
        if item.nameWords.contains(where: { $0.hasPrefix(token) }) { return 400 }
        if item.keywords.contains(where: { $0.hasPrefix(token) }) { return 250 }
        if token.count >= 3 && item.name.contains(token) { return 60 }
        for stem in stems(of: token) {
            if item.aliasSet.contains(stem) { return 900 }
            if item.nameWordSet.contains(stem) { return 600 }
            if item.keywordSet.contains(stem) { return 500 }
            if item.nameWords.contains(where: { $0.hasPrefix(stem) }) { return 400 }
            if item.keywords.contains(where: { $0.hasPrefix(stem) }) { return 250 }
        }
        return 0
    }

    /// "cats" is also tried as "cat", "boxes" as "box".
    private static func stems(of token: String) -> [String] {
        guard token.count >= 4, token.hasSuffix("s") else { return [] }
        return token.hasSuffix("es") ? [String(token.dropLast()), String(token.dropLast(2))] : [String(token.dropLast())]
    }

    private static func contains(_ haystack: ContiguousArray<CChar>, _ needle: ContiguousArray<CChar>) -> Bool {
        haystack.withUnsafeBufferPointer { hay in
            needle.withUnsafeBufferPointer { strstr(hay.baseAddress!, $0.baseAddress!) != nil }
        }
    }

    private static let fillerWords: Set<String> = [
        "and", "are", "for", "from", "have", "into", "its", "just", "like", "that", "the",
        "this", "very", "was", "with", "you", "your",
    ]

    /// Loose matches on any word of a query that matched nothing as a whole,
    /// offered to the on-device model as hints.
    public func related(to query: String, limit: Int = 24) -> [EmojiRecord] {
        let words = Self.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { $0.count >= 3 && !Self.fillerWords.contains($0) }
        var seen = Set<String>()
        var result: [EmojiRecord] = []
        for word in words {
            var matches = search(word, limit: 6)
            if word.count >= 5 { matches += search(String(word.prefix(4)), limit: 4) }
            for record in matches where result.count < limit && seen.insert(record.id).inserted {
                result.append(record)
            }
        }
        return result
    }

    private static func fold(_ string: String) -> String {
        string.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
