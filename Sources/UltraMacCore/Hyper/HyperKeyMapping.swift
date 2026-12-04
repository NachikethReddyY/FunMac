import Foundation

/// Builds and parses `hidutil` `UserKeyMapping` data.
///
/// `hidutil property --set` replaces the whole array, so every change merges
/// into the mapping the user already has. Entries for other keys are kept.
public enum HyperKeyMapping {
    /// One remap: `src` (HID usage) becomes `dst`.
    public struct Entry: Codable, Equatable, Sendable {
        public var src: Int
        public var dst: Int

        public init(src: Int, dst: Int) {
            self.src = src
            self.dst = dst
        }

        enum CodingKeys: String, CodingKey {
            case src = "HIDKeyboardModifierMappingSrc"
            case dst = "HIDKeyboardModifierMappingDst"
        }
    }

    /// The property `hidutil` reads and writes.
    static let propertyName = "UserKeyMapping"

    /// The entries that a Hyper key choice adds to `existing`.
    ///
    /// - `hyperKey == nil` adds nothing, so `existing` comes back unchanged.
    /// - An existing entry for the chosen key's source is replaced.
    /// - Calling this again on its own output gives the same result.
    public static func mergedEntries(hyperKey: HyperKeyKey?, existing: [Entry]) -> [Entry] {
        guard let hyperKey else { return existing }
        var merged = existing.filter { $0.src != hyperKey.hidUsage }
        merged.append(Entry(src: hyperKey.hidUsage, dst: HyperKeyTrigger.hidUsage))
        return merged
    }

    /// The JSON argument for `hidutil property --set` that applies a Hyper key.
    public static func hidutilJSON(hyperKey: HyperKeyKey?, existing: [Entry]) -> String {
        json(for: mergedEntries(hyperKey: hyperKey, existing: existing))
    }

    /// The JSON argument for `hidutil property --set` that writes `original` back.
    public static func restoreJSON(original: [Entry]) -> String {
        json(for: original)
    }

    /// Parses the output of `hidutil property --get UserKeyMapping`.
    ///
    /// Without `--matching`, `hidutil` prints a table with one row per service:
    /// `RegistryID  Key  Value`. Rows with `(null)` are empty. The non-empty rows
    /// are merged, so every remap already in place is kept. A bare value, a
    /// plist or JSON, is also accepted.
    ///
    /// `nil` means the output could not be read. The caller must then refuse to
    /// change the mapping, so the user's remaps are never overwritten blind.
    public static func parseGetOutput(_ output: String) -> [Entry]? {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if isEmptyValue(text) { return [] }
        guard text.split(separator: "\n").contains(where: { isRowStart($0) }) else {
            return parseValue(text)
        }

        var merged: [Entry] = []
        for chunk in rowValues(in: text) {
            let value = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
            if isEmptyValue(value) { continue }
            guard let entries = parseValue(value) else { return nil }
            for entry in entries where !merged.contains(entry) {
                merged.append(entry)
            }
        }
        return merged
    }

    // MARK: Private

    private static func json(for entries: [Entry]) -> String {
        struct Payload: Encodable {
            let UserKeyMapping: [Entry]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(Payload(UserKeyMapping: entries)),
              let text = String(data: data, encoding: .utf8) else {
            return #"{"UserKeyMapping":[]}"#
        }
        return text
    }

    private static func parseValue(_ text: String) -> [Entry]? {
        if let entries = parseJSON(text) { return entries }
        return parsePropertyList(text)
    }

    private static func isEmptyValue(_ text: String) -> Bool {
        text.isEmpty || text == "(null)" || text == "()"
    }

    /// Whether a table line starts a row for `UserKeyMapping`, such as `100000953   UserKeyMapping   (null)`.
    private static func isRowStart(_ line: Substring) -> Bool {
        guard let range = line.range(of: propertyName) else { return false }
        let head = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        return !head.isEmpty && head.allSatisfy { $0.isHexDigit }
    }

    /// The value text of each table row, from the text after the key up to the next row.
    private static func rowValues(in text: String) -> [String] {
        var chunks: [String] = []
        var current: String?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if isRowStart(line), let range = line.range(of: propertyName) {
                if let current { chunks.append(current) }
                current = String(line[range.upperBound...])
            } else if current != nil {
                current! += "\n" + line
            }
        }
        if let current { chunks.append(current) }
        return chunks
    }

    private static func parseJSON(_ text: String) -> [Entry]? {
        guard let data = text.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        if let payload = try? decoder.decode([String: [Entry]].self, from: data),
           let entries = payload[propertyName] {
            return entries
        }
        return try? decoder.decode([Entry].self, from: data)
    }

    private static func parsePropertyList(_ text: String) -> [Entry]? {
        guard let object = try? PropertyListSerialization.propertyList(
            from: Data(text.utf8), options: [], format: nil
        ) else { return nil }
        guard let dictionaries = object as? [[String: Any]] else { return nil }
        var entries: [Entry] = []
        for dictionary in dictionaries {
            guard let src = integer(dictionary["HIDKeyboardModifierMappingSrc"]),
                  let dst = integer(dictionary["HIDKeyboardModifierMappingDst"]) else { return nil }
            entries.append(Entry(src: src, dst: dst))
        }
        return entries
    }

    private static func integer(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber: number.intValue
        case let text as String: Int(text)
        default: nil
        }
    }
}
