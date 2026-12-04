import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// The Hyper chord: ⌃⌥⇧⌘, or ⌃⌥⌘ when Include Shift is off. Shown as ✦ when
/// the replace-with-glyph setting is on.
public enum HyperChord {
    public static let glyph = "✦"
    /// Symbols of the chord with shift, in macOS order.
    public static let symbolsWithShift = "⌃⌥⇧⌘"
    /// Symbols of the chord without shift.
    public static let symbolsWithoutShift = "⌃⌥⌘"

    /// Event flags the tap adds to keys held under Hyper.
    public static func flags(includeShift: Bool) -> CGEventFlags {
        var flags: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
        if includeShift { flags.insert(.maskShift) }
        return flags
    }

    /// Carbon modifier mask, for claiming Hyper combos in `HotkeyRegistry`.
    public static func carbonModifiers(includeShift: Bool) -> UInt32 {
        var mask = UInt32(controlKey | optionKey | cmdKey)
        if includeShift { mask |= UInt32(shiftKey) }
        return mask
    }

    /// The chord as text, or ✦ when `replaceWithGlyph` is on.
    public static func glyph(replaceWithGlyph: Bool, includeShift: Bool) -> String {
        if replaceWithGlyph { return glyph }
        return includeShift ? symbolsWithShift : symbolsWithoutShift
    }

    /// Replaces the Hyper chord at the start of a shortcut label with ✦.
    ///
    /// Only applies when a Hyper Key is set and `settings.replaceWithGlyph` is on.
    /// The ⌃⌥⌘ form is replaced only when Include Shift is off, because that
    /// is the chord Hyper sends in that mode.
    public static func label(_ text: String, settings: HyperKeySettings) -> String {
        guard settings.key != nil, settings.replaceWithGlyph else { return text }
        if text.hasPrefix(symbolsWithShift) {
            return glyph + text.dropFirst(symbolsWithShift.count)
        }
        if !settings.includeShift, text.hasPrefix(symbolsWithoutShift) {
            return glyph + text.dropFirst(symbolsWithoutShift.count)
        }
        return text
    }
}
