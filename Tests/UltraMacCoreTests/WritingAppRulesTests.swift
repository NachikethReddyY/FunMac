import Testing
@testable import UltraMacCore

@Suite struct WritingAppRulesTests {
    @Test func blockedAppsAreBlocked() {
        for id in WritingAppRules.blocked {
            #expect(WritingAppRules.access(bundleID: id) == .blocked, "\(id)")
        }
        #expect(WritingAppRules.access(bundleID: "com.apple.Passwords") == .blocked)
    }

    @Test func terminalsAreCopyOnly() {
        for id in WritingAppRules.terminals {
            #expect(WritingAppRules.access(bundleID: id) == .copyOnly, "\(id)")
        }
    }

    @Test func codeEditorsAndJetBrainsPrefixGetFullAccessWithoutUnderlines() {
        let settings = WritingSettings()
        for id in WritingAppRules.codeEditors {
            #expect(WritingAppRules.access(bundleID: id) == .full, "\(id)")
            #expect(!WritingAppRules.underlinesAllowed(bundleID: id, settings: settings), "\(id)")
        }
        let jetBrains = "com.jetbrains.intellij"
        #expect(WritingAppRules.access(bundleID: jetBrains) == .full)
        #expect(!WritingAppRules.underlinesAllowed(bundleID: jetBrains, settings: settings))
    }

    @Test func ordinaryAppGetsFullAccessAndUnderlines() {
        let id = "com.apple.Notes"
        #expect(WritingAppRules.access(bundleID: id) == .full)
        #expect(WritingAppRules.underlinesAllowed(bundleID: id, settings: WritingSettings()))
    }

    @Test func nilBundleIDHasFullAccessButNoUnderlines() {
        #expect(WritingAppRules.access(bundleID: nil) == .full)
        #expect(!WritingAppRules.underlinesAllowed(bundleID: nil, settings: WritingSettings()))
    }

    @Test func userExclusionTurnsUnderlinesOffCaseInsensitively() {
        var settings = WritingSettings()
        settings.excludedBundleIDs = ["com.example.Notes"]
        #expect(!WritingAppRules.underlinesAllowed(bundleID: "COM.EXAMPLE.notes", settings: settings))
        #expect(WritingAppRules.underlinesAllowed(bundleID: "com.example.Other", settings: settings))
    }

    @Test func underlinesOffInSettingsTurnsUnderlinesOff() {
        var settings = WritingSettings()
        settings.underlineAsYouType = false
        #expect(!WritingAppRules.underlinesAllowed(bundleID: "com.apple.Notes", settings: settings))
    }

    @Test func blockedAndTerminalAppsGetNoUnderlinesEvenIfAllowed() {
        let settings = WritingSettings()
        #expect(!WritingAppRules.underlinesAllowed(bundleID: "com.apple.Terminal", settings: settings))
        #expect(!WritingAppRules.underlinesAllowed(bundleID: "com.bitwarden.desktop", settings: settings))
    }
}
