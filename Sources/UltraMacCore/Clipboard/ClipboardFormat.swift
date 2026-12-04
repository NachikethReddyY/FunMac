import Foundation

/// The words the popup shows about an item. Pure, so it is unit-tested.
public enum ClipboardFormat {
    /// Most characters the preview shows.
    public static let previewLimit = 20_000
    private static let rowTitleLimit = 300

    /// The first line with something on it, without surrounding spaces. Empty
    /// when the text is blank.
    public static func firstLine(_ text: String) -> String {
        var rest = Substring(text)
        while !rest.isEmpty {
            let end = rest.firstIndex(where: \.isNewline) ?? rest.endIndex
            let line = rest[..<end].trimmingCharacters(in: .whitespaces)
            if !line.isEmpty { return line }
            rest = rest[end...].dropFirst()
        }
        return ""
    }

    /// The one line a row shows.
    public static func title(for item: ClipboardItem) -> String {
        switch item.payload {
        case .text(let text), .richText(_, let text):
            let line = firstLine(text)
            return line.isEmpty ? "Blank Text" : String(line.prefix(rowTitleLimit))
        case .image(_, let width, let height):
            return "Image \(width) × \(height)"
        case .files(let urls):
            return urls.map(\.lastPathComponent).joined(separator: ", ")
        }
    }

    /// "<App> · <relative time>", or only the time when the app is unknown.
    public static func subtitle(for item: ClipboardItem, now: Date = Date()) -> String {
        let time = relative(item.lastUsedAt, now: now)
        guard let app = item.sourceAppName, !app.isEmpty else { return time }
        return "\(app) · \(time)"
    }

    /// "312 characters, 48 words", "1200 × 800 pixels" or "3 files".
    public static func summary(for item: ClipboardItem) -> String {
        switch item.payload {
        case .text(let text), .richText(_, let text):
            let words = text.split(whereSeparator: \.isWhitespace).count
            return "\(counted(text.count, "character")), \(counted(words, "word"))"
        case .image(_, let width, let height):
            return "\(width) × \(height) pixels"
        case .files(let urls):
            return counted(urls.count, "file")
        }
    }

    /// True for a script (shebang), or when at least three lines have a brace,
    /// end in a semicolon or are indented. Such text is shown monospaced.
    public static func looksLikeCode(_ text: String) -> Bool {
        if text.hasPrefix("#!") { return true }
        var hits = 0
        for line in text.prefix(previewLimit).split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let indented = line.hasPrefix("\t") || line.hasPrefix("  ")
            if indented || trimmed.contains("{") || trimmed.hasSuffix(";") {
                hits += 1
                if hits >= 3 { return true }
            }
        }
        return false
    }

    /// The text the preview shows, and whether anything was cut off.
    public static func preview(_ text: String, limit: Int = previewLimit) -> (text: String, isTruncated: Bool) {
        guard let end = text.index(text.startIndex, offsetBy: limit, limitedBy: text.endIndex),
              end < text.endIndex
        else { return (text, false) }
        return (String(text[..<end]), true)
    }

    /// "2 min. ago". Anything under a minute is "Just now".
    public static func relative(_ date: Date, now: Date = Date()) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return "Just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: now)
    }

    private static func counted(_ count: Int, _ noun: String) -> String {
        count == 1 ? "1 \(noun)" : "\(count) \(noun)s"
    }
}
