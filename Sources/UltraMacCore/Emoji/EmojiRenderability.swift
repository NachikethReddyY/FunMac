import CoreText
import Foundation

public enum EmojiRenderability {
    @Sendable public static func canRender(_ record: EmojiRecord) -> Bool {
        record.category.isEmoji ? isSingleEmojiGlyph(record.character) : hasSystemGlyph(record.character)
    }

    static func isSingleEmojiGlyph(_ string: String) -> Bool {
        let font = CTFontCreateWithName("AppleColorEmoji" as CFString, 32, nil)
        let attributed = CFAttributedStringCreate(nil, string as CFString, [kCTFontAttributeName: font] as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attributed)
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        guard runs.count == 1 else { return false }
        let run = runs[0]
        guard CTRunGetGlyphCount(run) == 1 else { return false }
        let attrs = CTRunGetAttributes(run) as NSDictionary
        guard attrs[kCTFontAttributeName] != nil else { return false }
        let runFont = attrs[kCTFontAttributeName] as! CTFont
        return CTFontCopyPostScriptName(runFont) as String == "AppleColorEmoji"
    }

    static func hasSystemGlyph(_ string: String) -> Bool {
        let font = CTFontCreateUIFontForLanguage(.system, 16, nil)!
        let matched = CTFontCreateForString(font, string as CFString, CFRange(location: 0, length: string.utf16.count))
        return CTFontCopyPostScriptName(matched) as String != "LastResort"
    }
}
