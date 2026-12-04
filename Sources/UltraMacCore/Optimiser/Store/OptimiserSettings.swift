import Foundation
import Observation

/// The folder rules and the pause switch. Saved in UserDefaults under `funmac.optimiser.*` (decision D7).
@MainActor
@Observable
public final class OptimiserSettings {
    public static let rulesKey = "funmac.optimiser.rules"
    public static let pausedKey = "funmac.optimiser.paused"

    public private(set) var rules: [FolderRule]
    public private(set) var isPaused: Bool

    @ObservationIgnored private let defaults: UserDefaults
    /// Called after any change that affects which folders are watched.
    @ObservationIgnored public var onChange: (@MainActor () -> Void)?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.rulesKey),
           let decoded = try? JSONDecoder().decode([FolderRule].self, from: data) {
            rules = decoded
        } else {
            rules = []
        }
        isPaused = defaults.bool(forKey: Self.pausedKey)
    }

    public func rule(id: UUID) -> FolderRule? {
        rules.first { $0.id == id }
    }

    public func upsert(_ rule: FolderRule) {
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[index] = rule
        } else {
            rules.append(rule)
        }
        save()
    }

    public func remove(id: UUID) {
        rules.removeAll { $0.id == id }
        save()
    }

    public func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        defaults.set(paused, forKey: Self.pausedKey)
        onChange?()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(rules) {
            defaults.set(data, forKey: Self.rulesKey)
        }
        onChange?()
    }
}
