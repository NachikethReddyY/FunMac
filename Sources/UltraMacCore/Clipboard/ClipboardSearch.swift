import Foundation

/// Filters clipboard items for the popup's search box.
public enum ClipboardSearch {
    /// Items whose `searchText` contains `query`, ignoring case. An empty or
    /// whitespace-only query returns everything. The input order is kept.
    public static func filter(_ items: [ClipboardItem], query: String) -> [ClipboardItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { $0.searchText.localizedCaseInsensitiveContains(trimmed) }
    }
}
