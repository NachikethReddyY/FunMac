import CoreGraphics

public enum ImpactLevel {
    case none
    case small
    case big
}

public enum ImpactEffectPlanner {
    private static let words = ["POW!", "BAM!", "WHAM!", "BOOM!"]

    public static func level(clicksInLastSecond: Int) -> ImpactLevel {
        switch clicksInLastSecond {
        case ..<3: .none
        case 3...5: .small
        default: .big
        }
    }

    public static func word(clicksInLastSecond: Int) -> String? {
        guard level(clicksInLastSecond: clicksInLastSecond) == .big else { return nil }
        return words[(clicksInLastSecond - 6) % words.count]
    }
}

struct ImpactBurst: Identifiable {
    static let lifetime = Duration.milliseconds(450)

    let id: Int
    let position: CGPoint
    let createdAt: ContinuousClock.Instant
    let level: ImpactLevel
    let word: String?

    var expiresAt: ContinuousClock.Instant { createdAt + Self.lifetime }
}

/// Bounded storage in chronological order.
struct ImpactBurstBuffer {
    private static let capacity = 4
    private(set) var bursts: [ImpactBurst] = []

    mutating func append(_ burst: ImpactBurst) {
        if bursts.count == Self.capacity {
            bursts.removeFirst()
        }
        bursts.append(burst)
    }

    mutating func removeExpired(at now: ContinuousClock.Instant) {
        bursts.removeAll { $0.expiresAt <= now }
    }
}
