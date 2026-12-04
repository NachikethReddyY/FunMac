import Foundation
import Testing
@testable import UltraMacCore

struct EmojiCatalogTests {
    @Test func bundledDataAndCategories() async {
        let catalog = await EmojiCatalog.load(canRender: { _ in true })
        let emoji = catalog.records.filter { $0.category.isEmoji }
        let symbols = catalog.records.filter { !$0.category.isEmoji }
        #expect(emoji.count > 1_800)
        #expect(symbols.count > 800)
        #expect(Set(catalog.records.map(\.character)).count == catalog.records.count)
        #expect(catalog.records.allSatisfy { !$0.name.isEmpty })
        #expect(catalog.records.allSatisfy { !$0.character.unicodeScalars.contains { (0x1F3FB...0x1F3FF).contains(Int($0.value)) } })
        #expect(Set(catalog.records.map(\.category)) == Set(EmojiCategory.allCases))
        #expect(catalog.records.map(\.order) == catalog.records.map(\.order).sorted())
        #expect(catalog.record(for: "😂")?.keywords.contains("joy") == true)
        #expect(catalog.record(for: "€")?.category == .currency)
        #expect(catalog.record(for: "⌘")?.category == .technical)
        #expect(catalog.record(for: "⌘")?.aliases.contains("cmd") == true)
        #expect(catalog.records.filter { $0.character.replacingOccurrences(of: "️", with: "") == "↔" }.count == 1)
        #expect(catalog.record(for: "❤")?.character == "❤️")
        #expect(await EmojiCatalog.load(canRender: { _ in false }).records.isEmpty)
    }

    @Test func malformedLinesAreSkipped() {
        let records = EmojiCatalog.parse("😀\tsmileys\tgrinning face\tface|grin\nwrong\tline\n€\tcurrency\teuro\tcurrency")
        #expect(records.count == 2)
    }
}
