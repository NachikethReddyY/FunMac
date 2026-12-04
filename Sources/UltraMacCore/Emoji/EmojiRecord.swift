import Foundation

public enum EmojiCategory: String, CaseIterable, Codable, Sendable {
    case smileys, people, animals, food, travel, activities, objects, symbols, flags
    case arrows, math, currency, technical, shapes, other

    public var title: String {
        switch self {
        case .smileys: "Smileys & Emotion"
        case .people: "People & Body"
        case .animals: "Animals & Nature"
        case .food: "Food & Drink"
        case .travel: "Travel & Places"
        case .activities: "Activities"
        case .objects: "Objects"
        case .symbols: "Symbols"
        case .flags: "Flags"
        case .arrows: "Arrows"
        case .math: "Math"
        case .currency: "Currency"
        case .technical: "Keyboard & Technical"
        case .shapes: "Shapes"
        case .other: "Other Symbols"
        }
    }

    public var isEmoji: Bool { Self.allCases.prefix(9).contains(self) }
}

public struct EmojiRecord: Hashable, Identifiable, Sendable {
    public let character: String
    public let category: EmojiCategory
    public let name: String
    public let keywords: [String]
    public let aliases: [String]
    public let order: Int

    public var id: String { character }
    public var displayName: String {
        guard let first = name.first else { return name }
        return first.uppercased() + name.dropFirst()
    }

    public init(character: String, category: EmojiCategory, name: String,
                keywords: [String] = [], aliases: [String] = [], order: Int = 0) {
        self.character = character
        self.category = category
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.keywords = keywords.map { $0.lowercased() }
        self.aliases = aliases.map { $0.lowercased() }
        self.order = order
    }
}
