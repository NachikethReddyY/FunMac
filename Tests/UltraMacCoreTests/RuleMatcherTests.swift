import Foundation
import Testing
@testable import UltraMacCore

struct RuleMatcherTests {
    private let firstAutomationID = UUID()
    private let secondAutomationID = UUID()
    private let thirdAutomationID = UUID()

    private func facts(
        name: String = "shot.png",
        relativePath: String = "shot.png",
        kind: ImageKind = .png,
        bytes: Int64 = 1_000,
        longEdge: Int? = nil
    ) -> FileFacts {
        FileFacts(
            name: name,
            relativePath: relativePath,
            kind: kind,
            bytes: bytes,
            longEdge: longEdge
        )
    }

    private func rule(
        typeMode: TypeMode = .allImages,
        ignorePatterns: [String] = [],
        minBytes: Int64? = nil,
        maxBytes: Int64? = nil,
        automations: [Automation] = []
    ) -> FolderRule {
        FolderRule(
            folderPath: "~/Pictures",
            typeMode: typeMode,
            ignorePatterns: ignorePatterns,
            minBytes: minBytes,
            maxBytes: maxBytes,
            automations: automations
        )
    }

    @Test func testSkipReasonsAreCheckedInPriorityOrder() {
        var file = facts(
            kind: .other,
            bytes: 1,
            longEdge: nil
        )
        file.isHidden = true
        file.isCloudPlaceholder = true
        file.isOptimisedMarker = true

        let strictRule = rule(
            typeMode: .whitelist([]),
            ignorePatterns: ["*.png"],
            minBytes: 10,
            maxBytes: 0
        )
        #expect(RuleMatcher.decide(facts: file, rule: strictRule) == .skip(.hidden))

        file.isHidden = false
        #expect(RuleMatcher.decide(facts: file, rule: strictRule) == .skip(.cloudPlaceholder))

        file.isCloudPlaceholder = false
        #expect(RuleMatcher.decide(facts: file, rule: strictRule) == .skip(.notAnImage))

        file.kind = .png
        #expect(RuleMatcher.decide(facts: file, rule: strictRule) == .skip(.alreadyOptimised))

        file.isOptimisedMarker = false
        #expect(RuleMatcher.decide(facts: file, rule: strictRule) == .skip(.ignoredByPattern))

        let noPatternRule = rule(typeMode: .whitelist([]), minBytes: 10, maxBytes: 0)
        #expect(RuleMatcher.decide(facts: file, rule: noPatternRule) == .skip(.typeExcluded))

        let blacklistRule = rule(typeMode: .blacklist([.png]), minBytes: 10, maxBytes: 0)
        #expect(RuleMatcher.decide(facts: file, rule: blacklistRule) == .skip(.typeExcluded))

        let minRule = rule(minBytes: 10)
        #expect(RuleMatcher.decide(facts: file, rule: minRule) == .skip(.tooSmall))

        let maxRule = rule(maxBytes: 0)
        #expect(RuleMatcher.decide(facts: file, rule: maxRule) == .skip(.tooLarge))

        #expect(RuleMatcher.decide(facts: file, rule: rule()) == .skip(.noMatchingAutomation))
    }

    @Test func testBlacklistAndWhitelistDecideTypeExclusion() throws {
        let automation = Automation(
            id: firstAutomationID,
            name: "PNG only",
            filter: FilterCondition(kinds: [.png]),
            steps: [.optimise(.smaller)]
        )
        let allowed = rule(typeMode: .whitelist([.png]), automations: [automation])
        let png = facts()
        #expect(RuleMatcher.decide(facts: png, rule: allowed) == .run(automationID: firstAutomationID))

        let blocked = rule(typeMode: .blacklist([.png]), automations: [automation])
        #expect(RuleMatcher.decide(facts: png, rule: blocked) == .skip(.typeExcluded))

        let jpeg = facts(name: "shot.jpg", relativePath: "shot.jpg", kind: .jpeg)
        #expect(RuleMatcher.decide(facts: jpeg, rule: allowed) == .skip(.typeExcluded))

        let allImages = rule(automations: [automation])
        #expect(RuleMatcher.decide(facts: jpeg, rule: allImages) == .skip(.noMatchingAutomation))
    }

    @Test func testFirstEnabledMatchingAutomationWins() {
        let disabled = Automation(
            id: secondAutomationID,
            name: "Disabled",
            isEnabled: false,
            filter: .any,
            steps: []
        )
        let named = Automation(
            id: firstAutomationID,
            name: "Named",
            filter: FilterCondition(nameContains: "shot"),
            steps: []
        )
        let fallback = Automation(id: thirdAutomationID, name: "Fallback", filter: .any, steps: [])
        let folderRule = rule(automations: [disabled, named, fallback])

        #expect(
            RuleMatcher.decide(facts: facts(name: "SHOT-1.png"), rule: folderRule)
                == .run(automationID: firstAutomationID)
        )
        #expect(
            RuleMatcher.decide(facts: facts(name: "other.png"), rule: folderRule)
                == .run(automationID: thirdAutomationID)
        )

        let onlyDisabled = rule(automations: [disabled])
        #expect(
            RuleMatcher.decide(facts: facts(), rule: onlyDisabled) == .skip(.noMatchingAutomation)
        )
    }

    @Test func testFilterConditions() {
        let file = facts(name: "IMG_1234.PNG", bytes: 500, longEdge: 2048)

        #expect(RuleMatcher.filterMatches(.any, facts: file))
        #expect(RuleMatcher.filterMatches(FilterCondition(kinds: [.png]), facts: file))
        #expect(!RuleMatcher.filterMatches(FilterCondition(kinds: [.jpeg]), facts: file))
        #expect(RuleMatcher.filterMatches(FilterCondition(nameContains: "img"), facts: file))
        #expect(RuleMatcher.filterMatches(FilterCondition(nameContains: "1234"), facts: file))
        #expect(!RuleMatcher.filterMatches(FilterCondition(nameContains: "jpg"), facts: file))
        #expect(RuleMatcher.filterMatches(FilterCondition(minBytes: 500), facts: file))
        #expect(!RuleMatcher.filterMatches(FilterCondition(minBytes: 501), facts: file))
        #expect(RuleMatcher.filterMatches(FilterCondition(maxBytes: 500), facts: file))
        #expect(!RuleMatcher.filterMatches(FilterCondition(maxBytes: 499), facts: file))
        #expect(RuleMatcher.filterMatches(FilterCondition(minLongEdge: 2048), facts: file))
        #expect(!RuleMatcher.filterMatches(FilterCondition(minLongEdge: 2049), facts: file))

        var unknownSize = file
        unknownSize.longEdge = nil
        #expect(!RuleMatcher.filterMatches(FilterCondition(minLongEdge: 1), facts: unknownSize))
    }

    @Test func testIgnorePatternBeatsAutomation() {
        let automation = Automation(
            id: firstAutomationID,
            name: "Everything",
            filter: .any,
            steps: [.stripMetadata]
        )
        let folderRule = rule(ignorePatterns: ["*.png"], automations: [automation])
        #expect(RuleMatcher.decide(facts: facts(), rule: folderRule) == .skip(.ignoredByPattern))
    }
}
