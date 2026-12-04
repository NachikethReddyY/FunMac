import Foundation
import Testing
@testable import UltraMacCore

private func makeDefaults() -> UserDefaults {
    let name = "HyperKeySettingsTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@Test func defaultsWhenNothingStored() {
    let settings = HyperKeySettings.load(from: makeDefaults())
    #expect(settings.key == nil)
    #expect(settings.includeShift)
    #expect(settings.replaceWithGlyph)
    #expect(settings.originalMapping == nil)
}

@Test func roundTripPreservesEveryField() {
    let defaults = makeDefaults()
    let saved = HyperKeySettings(
        key: .rightCommand,
        includeShift: false,
        replaceWithGlyph: false,
        originalMapping: [HyperKeyMapping.Entry(src: 1, dst: 2)]
    )
    saved.save(to: defaults)
    #expect(HyperKeySettings.load(from: defaults) == saved)
}

@Test func savesUnderUltraMacKey() {
    let defaults = makeDefaults()
    HyperKeySettings(key: .capsLock).save(to: defaults)
    #expect(defaults.data(forKey: "funmac.hyper.settings") != nil)
    #expect(HyperKeySettings.defaultsKey == "funmac.hyper.settings")
}

@Test func corruptDataFallsBackToDefaults() {
    let defaults = makeDefaults()
    defaults.set(Data("not json".utf8), forKey: HyperKeySettings.defaultsKey)
    #expect(HyperKeySettings.load(from: defaults) == HyperKeySettings())
}

@Test func partialDataFillsMissingFieldsWithDefaults() {
    let defaults = makeDefaults()
    defaults.set(Data(#"{"key":"capsLock"}"#.utf8), forKey: HyperKeySettings.defaultsKey)
    let settings = HyperKeySettings.load(from: defaults)
    #expect(settings.key == .capsLock)
    #expect(settings.includeShift)
    #expect(settings.replaceWithGlyph)
}
