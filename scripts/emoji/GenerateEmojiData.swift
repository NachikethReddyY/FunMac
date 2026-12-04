import Foundation

struct Annotation { var name: String?; var keywords: [String] = [] }

func fail(_ message: String) -> Never { fputs("error: \(message)\n", stderr); exit(1) }
func json(_ path: String) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as? [String: Any] ?? [:]
}
func annotations(_ root: [String: Any], key: String) -> [String: Annotation] {
    let top = root[key] as? [String: Any]
    let values = (top?["annotations"] as? [String: Any]) ?? [:]
    var result: [String: Annotation] = [:]
    for (character, raw) in values {
        guard let fields = raw as? [String: Any] else { continue }
        result[character] = Annotation(name: (fields["tts"] as? [String])?.first,
                                       keywords: fields["default"] as? [String] ?? [])
    }
    return result
}
func normalized(_ value: String) -> String { value.replacingOccurrences(of: "\u{FE0F}", with: "") }
func decodeSequence(_ value: String) -> String? {
    let scalars = value.split(whereSeparator: \.isWhitespace).compactMap { UInt32($0, radix: 16).flatMap(Unicode.Scalar.init) }
    guard scalars.count == value.split(whereSeparator: \.isWhitespace).count, !scalars.isEmpty else { return nil }
    return String(String.UnicodeScalarView(scalars))
}
func clean(_ value: String) -> String {
    value.lowercased().replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
}
func categoryName(_ group: String) -> String? {
    switch group {
    case "Smileys & Emotion": "smileys"
    case "People & Body": "people"
    case "Animals & Nature": "animals"
    case "Food & Drink": "food"
    case "Travel & Places": "travel"
    case "Activities": "activities"
    case "Objects": "objects"
    case "Symbols": "symbols"
    case "Flags": "flags"
    default: nil
    }
}
func hasTone(_ s: String) -> Bool { s.unicodeScalars.contains { (0x1F3FB...0x1F3FF).contains(Int($0.value)) } }
func isSymbol(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .mathSymbol, .currencySymbol, .otherSymbol: true
    default: false
    }
}
func inRange(_ value: UInt32, _ start: UInt32, _ end: UInt32) -> Bool { (start...end).contains(value) }
func symbolCategory(_ value: UInt32, name: String) -> String? {
    if inRange(value, 0x2190, 0x21FF) || inRange(value, 0x27F0, 0x27FF) || inRange(value, 0x2900, 0x297F) { return "arrows" }
    if inRange(value, 0x2B00, 0x2BFF) && name.contains("ARROW") { return "arrows" }
    if inRange(value, 0x2200, 0x22FF) || inRange(value, 0x27C0, 0x27EF) || inRange(value, 0x2980, 0x29FF) || inRange(value, 0x2A00, 0x2AFF) || inRange(value, 0x0391, 0x03C9) || [0x00B0,0x00B1,0x00D7,0x00F7,0x00AC,0x00B5].contains(value) { return "math" }
    if inRange(value, 0x2300, 0x23FF) || inRange(value, 0x2400, 0x243F) { return "technical" }
    if inRange(value, 0x25A0, 0x25FF) || inRange(value, 0x2500, 0x259F) || inRange(value, 0x1F780, 0x1F7FF) || inRange(value, 0x2B00, 0x2BFF) { return "shapes" }
    if inRange(value, 0x2100, 0x214F) || inRange(value, 0x2150, 0x218F) || inRange(value, 0x2600, 0x26FF) || inRange(value, 0x2700, 0x27BF) || inRange(value, 0x2010, 0x2027) || inRange(value, 0x2030, 0x205E) || inRange(value, 0x00A1, 0x00BF) || [0x2022,0x2020,0x2021,0x2030,0x2032,0x2033,0x00A7,0x00B6,0x00A9,0x00AE,0x00B0,0x00B1,0x00D7,0x00F7,0x00AC,0x00B5].contains(value) { return "other" }
    return nil
}

let args = CommandLine.arguments
 guard args.count == 2 else { fail("usage: swift GenerateEmojiData.swift <download-directory>") }
let dir = args[1]
let emojiPath = dir + "/emoji-test.txt"
let full = try annotations(json(dir + "/annotations.json"), key: "annotations")
let derived = try annotations(json(dir + "/annotationsDerived.json"), key: "annotationsDerived")
let source = try String(contentsOfFile: emojiPath, encoding: .utf8)
let version = source.components(separatedBy: .newlines).first(where: { $0.hasPrefix("# Version:") })?.replacingOccurrences(of: "# Version:", with: "").trimmingCharacters(in: .whitespaces) ?? "17.0"
var rows: [(String,String,String,String)] = []
var group = ""
for line in source.components(separatedBy: .newlines) {
    if line.hasPrefix("# group: ") { group = String(line.dropFirst("# group: ".count)); continue }
    guard let sep = line.range(of: ";"), let hash = line.firstIndex(of: "#"), sep.upperBound <= hash,
          line[sep.upperBound..<hash].trimmingCharacters(in: .whitespaces) == "fully-qualified",
          let cat = categoryName(group) else { continue }
    guard let chars = decodeSequence(String(line[..<sep.lowerBound]).trimmingCharacters(in: .whitespaces)) else { continue }
    let tail = line[hash...]
    guard !hasTone(chars) else { continue }
    let comment = String(tail.dropFirst()).trimmingCharacters(in: .whitespaces)
    let words = comment.split(separator: " ").dropFirst(2).joined(separator: " ")
    let note = full[chars] ?? derived[chars] ?? full[normalized(chars)] ?? derived[normalized(chars)]
    let name = clean(note?.name ?? words)
    guard !name.isEmpty else { continue }
    let keywords = (note?.keywords ?? []).map(clean).filter { !$0.isEmpty && (!$0.split(separator: " ").allSatisfy { name.split(separator: " ").contains($0) } || $0 == "joy") }
    rows.append((chars,cat,name,Array(Set(keywords)).sorted().joined(separator: "|")))
}
let emojiCharacters = Set(rows.map { normalized($0.0) })
let explicit = Set([0x2022,0x2020,0x2021,0x2030,0x2032,0x2033,0x00A7,0x00B6,0x00A9,0x00AE,0x00B0,0x00B1,0x00D7,0x00F7,0x00AC,0x00B5])
var symbols: [(String,String,String,String)] = []
for value in UInt32(0)...UInt32(0x1FFFF) {
    guard let scalar = Unicode.Scalar(value), !hasTone(String(scalar)),
          isSymbol(scalar) || explicit.contains(Int(value)) ||
            (inRange(value, 0x0391, 0x03C9) && scalar.properties.generalCategory != .unassigned) else { continue }
    let character = String(scalar)
    guard !emojiCharacters.contains(normalized(character) + "\u{FE0F}") && !emojiCharacters.contains(normalized(character)) else { continue }
    let unicodeName = scalar.properties.name ?? ""
    guard let category = (scalar.properties.generalCategory == .currencySymbol ? "currency" : symbolCategory(value, name: unicodeName)) else { continue }
    let note = full[character] ?? derived[character]
    let name = clean(note?.name ?? unicodeName)
    guard !name.isEmpty else { continue }
    let keys = Array(Set((note?.keywords ?? []).map(clean).filter { !$0.isEmpty })).sorted().joined(separator: "|")
    symbols.append((character,category,name,keys))
}
let categoryOrder = ["arrows","math","currency","technical","shapes","other"]
symbols.sort { a,b in
    let ai = categoryOrder.firstIndex(of:a.1) ?? 99, bi = categoryOrder.firstIndex(of:b.1) ?? 99
    if ai != bi { return ai < bi }
    return (a.0.unicodeScalars.first?.value ?? 0) < (b.0.unicodeScalars.first?.value ?? 0)
}
rows += symbols
var seen = Set<String>()
for row in rows {
    guard seen.insert(row.0).inserted else { fail("duplicate character \(row.0)") }
    for field in [row.0, row.1, row.2, row.3] where field.contains("\t") || field.contains("\n") || field.contains("\r") || field.contains("\"\"\"##") { fail("unsafe field in row for \(row.0)") }
}
let tsv = rows.map { [$0.0, $0.1, $0.2, $0.3].joined(separator: "\t") }.joined(separator: "\n")
let cldrVersion = "48.0.0"
let output = [
    "// EmojiData.generated.swift — GENERATED by scripts/generate-emoji-data.sh. Do not edit.",
    "// Emoji \(version), CLDR \(cldrVersion) annotations, symbol names from toolchain Unicode data.",
    "// Contains data derived from Unicode, Inc. files under the Unicode License v3;",
    "// see THIRD_PARTY_NOTICES.md.",
    "enum EmojiData {",
    "    static let version = \"emoji \(version), cldr \(cldrVersion)\"",
    "    static let tsv = ##\"\"\"",
    tsv,
    "\"\"\"##",
    "}"
].joined(separator: "\n")
try output.write(toFile: "Sources/UltraMacCore/Emoji/EmojiData.generated.swift", atomically: true, encoding: .utf8)
print("Generated \(rows.count) records (\(rows.count - symbols.count) emoji, \(symbols.count) symbols), emoji \(version), CLDR \(cldrVersion)")
