import Foundation

public struct EmojiCatalog: Sendable {
    public let records: [EmojiRecord]
    private let byCharacter: [String: EmojiRecord]

    public init(records: [EmojiRecord]) {
        self.records = records.sorted { $0.order < $1.order }
        self.byCharacter = Dictionary(self.records.map { (Self.normalized($0.character), $0) }, uniquingKeysWith: { first, _ in first })
    }

    public static func load(
        canRender: @escaping @Sendable (EmojiRecord) -> Bool = EmojiRenderability.canRender
    ) async -> EmojiCatalog {
        await Task.detached(priority: .userInitiated) {
            let parsed = parse(EmojiData.tsv)
            let aliased = parsed.map { record in
                EmojiRecord(character: record.character, category: record.category, name: record.name,
                            keywords: record.keywords,
                            aliases: EmojiAliases.table.compactMap { alias, chars in chars.contains(record.character) ? alias : nil },
                            order: record.order)
            }
            return EmojiCatalog(records: aliased.filter(canRender))
        }.value
    }

    public func record(for character: String) -> EmojiRecord? { byCharacter[Self.normalized(character)] }
    public func records(in category: EmojiCategory) -> [EmojiRecord] { records.filter { $0.category == category } }

    static func parse(_ tsv: String) -> [EmojiRecord] {
        tsv.split(whereSeparator: \.isNewline).enumerated().compactMap { index, line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count == 4,
                  let category = EmojiCategory(rawValue: String(fields[1])) else { return nil }
            let character = String(fields[0]), name = String(fields[2])
            guard !character.isEmpty, !name.isEmpty else { return nil }
            let keywords = fields[3].split(separator: "|", omittingEmptySubsequences: true).map(String.init)
            return EmojiRecord(character: character, category: category, name: name, keywords: keywords, order: index)
        }
    }

    private static func normalized(_ string: String) -> String {
        string.replacingOccurrences(of: "\u{FE0F}", with: "")
    }
}
