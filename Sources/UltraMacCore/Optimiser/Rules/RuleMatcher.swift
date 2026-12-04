import Foundation

/// Pure decision logic for one file against one folder rule.
public enum RuleMatcher {
    /// Returns the first enabled automation whose filter matches, or the reason
    /// the file was skipped. Checks run in priority order so that the log shows
    /// the most relevant reason.
    public static func decide(facts: FileFacts, rule: FolderRule) -> RuleDecision {
        if facts.isHidden { return .skip(.hidden) }
        if facts.isCloudPlaceholder { return .skip(.cloudPlaceholder) }
        if facts.kind == .other { return .skip(.notAnImage) }
        if facts.isOptimisedMarker { return .skip(.alreadyOptimised) }

        if IgnorePatterns(lines: rule.ignorePatterns).matches(relativePath: facts.relativePath) {
            return .skip(.ignoredByPattern)
        }

        switch rule.typeMode {
        case .blacklist(let excluded):
            if excluded.contains(facts.kind) { return .skip(.typeExcluded) }
        case .whitelist(let allowed):
            if !allowed.contains(facts.kind) { return .skip(.typeExcluded) }
        }

        if let minBytes = rule.minBytes, facts.bytes < minBytes { return .skip(.tooSmall) }
        if let maxBytes = rule.maxBytes, facts.bytes > maxBytes { return .skip(.tooLarge) }

        for automation in rule.automations where automation.isEnabled {
            if filterMatches(automation.filter, facts: facts) {
                return .run(automationID: automation.id)
            }
        }
        return .skip(.noMatchingAutomation)
    }

    /// A `nil` condition means "no restriction on this field".
    public static func filterMatches(_ filter: FilterCondition, facts: FileFacts) -> Bool {
        if let kinds = filter.kinds, !kinds.contains(facts.kind) { return false }
        if let minBytes = filter.minBytes, facts.bytes < minBytes { return false }
        if let maxBytes = filter.maxBytes, facts.bytes > maxBytes { return false }
        if let needle = filter.nameContains,
           facts.name.range(of: needle, options: [.caseInsensitive]) == nil { return false }
        if let minLongEdge = filter.minLongEdge {
            guard let edge = facts.longEdge, edge >= minLongEdge else { return false }
        }
        return true
    }
}
