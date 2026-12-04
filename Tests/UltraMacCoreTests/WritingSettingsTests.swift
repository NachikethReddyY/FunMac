import Foundation
import Testing
@testable import UltraMacCore

@MainActor
@Suite struct WritingSettingsTests {
    /// A throwaway suite, so the app's real defaults are never touched.
    private func makeDefaults() -> (UserDefaults, String) {
        let name = "WritingSettingsTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    @Test func defaultsWhenNothingIsSaved() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = WritingSettingsStore(defaults: defaults)
        #expect(store.value == WritingSettings())
        #expect(store.ignoredWords.isEmpty)
    }

    @Test func settingsRoundTripThroughDefaults() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = WritingSettingsStore(defaults: defaults)
        store.update { $0.underlineGrammar = false; $0.debounceMilliseconds = 900 }

        let reopened = WritingSettingsStore(defaults: defaults)
        #expect(reopened.value.underlineGrammar == false)
        #expect(reopened.value.debounceMilliseconds == 900)
    }

    @Test func corruptSettingsJSONGivesDefaults() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data("not json {".utf8), forKey: WritingSettingsStore.settingsKey)
        let store = WritingSettingsStore(defaults: defaults)
        #expect(store.value == WritingSettings())
    }

    @Test func onChangeFiresOnlyForRealChanges() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = WritingSettingsStore(defaults: defaults)
        var calls: [WritingSettings] = []
        store.onChange = { calls.append($0) }

        store.update { $0.underlineSpelling = true }      // already true: no change
        #expect(calls.isEmpty)

        store.update { $0.underlineSpelling = false }
        #expect(calls.count == 1)
        #expect(calls.first?.underlineSpelling == false)
    }

    @Test func ignoredWordsHaveNoDuplicatesAndAreCaseSensitive() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = WritingSettingsStore(defaults: defaults)
        store.addIgnoredWord("Ultra")
        store.addIgnoredWord("Ultra")
        store.addIgnoredWord("ultra")
        #expect(store.ignoredWords == ["Ultra", "ultra"])

        store.removeIgnoredWord("Ultra")
        #expect(store.ignoredWords == ["ultra"])

        let reopened = WritingSettingsStore(defaults: defaults)
        #expect(reopened.ignoredWords == ["ultra"])

        store.clearIgnoredWords()
        #expect(store.ignoredWords.isEmpty)
    }

    @Test func excludeAndIncludeIgnoreCaseAndDoNotDuplicate() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = WritingSettingsStore(defaults: defaults)
        store.exclude(bundleID: "com.example.Notes")
        store.exclude(bundleID: "COM.EXAMPLE.NOTES")
        #expect(store.value.excludedBundleIDs == ["com.example.Notes"])

        store.include(bundleID: "com.EXAMPLE.notes")
        #expect(store.value.excludedBundleIDs.isEmpty)
    }

    @Test func reloadPicksUpSavedChangesAndNotifies() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let store = WritingSettingsStore(defaults: defaults)
        var notified = 0
        store.onChange = { _ in notified += 1 }

        let other = WritingSettingsStore(defaults: defaults)
        other.update { $0.underlineAsYouType = false }
        store.reload()
        #expect(store.value.underlineAsYouType == false)
        #expect(notified == 1)
    }
}
