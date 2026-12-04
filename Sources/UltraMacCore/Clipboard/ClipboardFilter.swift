import Foundation

/// The popup's type filter.
public enum ClipboardFilter: CaseIterable, Sendable {
    case all
    case text
    case images
    case files
    case pinned

    public var title: String {
        switch self {
        case .all: "All"
        case .text: "Text"
        case .images: "Images"
        case .files: "Files"
        case .pinned: "Pinned"
        }
    }

    /// The kinds the store should return. Nil means every kind.
    public var kinds: Set<ClipboardItemKind>? {
        switch self {
        case .all, .pinned: nil
        case .text: [.text, .richText]
        case .images: [.image]
        case .files: [.file]
        }
    }

    public var pinnedOnly: Bool { self == .pinned }

    public func matches(_ item: ClipboardItem) -> Bool {
        if pinnedOnly && !item.pinned { return false }
        return kinds?.contains(item.kind) ?? true
    }

    /// The next filter, wrapping around. `backwards` goes the other way.
    public func cycled(backwards: Bool = false) -> ClipboardFilter {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + (backwards ? all.count - 1 : 1)) % all.count]
    }

    /// The matching items grouped for the list, keeping their order. "Pinned"
    /// and "Recent" headings appear only under All when something is pinned.
    /// Empty sections are left out.
    public static func sections(
        _ items: [ClipboardItem],
        filter: ClipboardFilter
    ) -> [(title: String?, items: [ClipboardItem])] {
        let matching = items.filter(filter.matches)
        guard !matching.isEmpty else { return [] }
        let pinned = matching.filter(\.pinned)
        guard filter == .all, !pinned.isEmpty else { return [(nil, matching)] }
        let recent = matching.filter { !$0.pinned }
        var result: [(title: String?, items: [ClipboardItem])] = [("Pinned", pinned)]
        if !recent.isEmpty { result.append(("Recent", recent)) }
        return result
    }

    /// The row Command+`digit` pastes: 1 is the first row. Nil when the digit is
    /// outside 1…9 or there is no such row.
    public static func quickIndex(forKeyEquivalent digit: Int, in flat: [ClipboardItem]) -> Int? {
        guard (1...9).contains(digit), digit <= flat.count else { return nil }
        return digit - 1
    }
}
