import Foundation
import Observation

/// The Spelling & Grammar settings and the words the person chose to ignore.
/// Both are saved in UserDefaults under the `funmac.writing.` prefix.
@MainActor
@Observable
public final class WritingSettingsStore {
    public static let settingsKey = "funmac.writing.settings"          // JSON WritingSettings
    public static let ignoredWordsKey = "funmac.writing.ignoredWords"  // [String]

    @ObservationIgnored private let defaults: UserDefaults

    public private(set) var value: WritingSettings
    public private(set) var ignoredWords: [String]

    /// Called after a real change to `value`, from `update` or `reload`.
    @ObservationIgnored public var onChange: (@MainActor (WritingSettings) -> Void)?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        value = Self.loadSettings(defaults: defaults)
        ignoredWords = Self.loadIgnoredWords(defaults: defaults)
    }

    /// Applies `change` to a copy. When that changes anything, saves it and calls `onChange`.
    public func update(_ change: (inout WritingSettings) -> Void) {
        var copy = value
        change(&copy)
        guard copy != value else { return }
        value = copy
        save()
        onChange?(value)
    }

    /// Re-reads both values from UserDefaults. Calls `onChange` if the settings changed.
    public func reload() {
        let previous = value
        value = Self.loadSettings(defaults: defaults)
        ignoredWords = Self.loadIgnoredWords(defaults: defaults)
        if value != previous {
            onChange?(value)
        }
    }

    /// Adds the word unless it is already there (case-sensitive).
    public func addIgnoredWord(_ word: String) {
        guard !word.isEmpty, !ignoredWords.contains(word) else { return }
        ignoredWords.append(word)
        saveIgnoredWords()
    }

    public func removeIgnoredWord(_ word: String) {
        guard ignoredWords.contains(word) else { return }
        ignoredWords.removeAll { $0 == word }
        saveIgnoredWords()
    }

    public func clearIgnoredWords() {
        guard !ignoredWords.isEmpty else { return }
        ignoredWords = []
        saveIgnoredWords()
    }

    /// Excludes the app from underlines. Bundle IDs compare case-insensitively.
    public func exclude(bundleID: String) {
        update { settings in
            guard !settings.excludedBundleIDs.contains(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame })
            else { return }
            settings.excludedBundleIDs.append(bundleID)
        }
    }

    public func include(bundleID: String) {
        update { settings in
            settings.excludedBundleIDs.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
        }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(value), forKey: Self.settingsKey)
    }

    private func saveIgnoredWords() {
        defaults.set(ignoredWords, forKey: Self.ignoredWordsKey)
    }

    /// The saved settings, or the defaults when there are none or they cannot be read.
    private static func loadSettings(defaults: UserDefaults) -> WritingSettings {
        defaults.data(forKey: settingsKey)
            .flatMap { try? JSONDecoder().decode(WritingSettings.self, from: $0) } ?? WritingSettings()
    }

    private static func loadIgnoredWords(defaults: UserDefaults) -> [String] {
        defaults.stringArray(forKey: ignoredWordsKey) ?? []
    }
}
