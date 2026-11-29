import Foundation

/// Turns raw click timestamps into an animation boost.
///
/// Rapid clicking should make the hand tap harder, but only up to a cap so
/// spam clicking can never produce an unbounded animation.
public struct ClickRateTracker {
    /// Only clicks within this many seconds of the newest click count.
    public static let window: TimeInterval = 1
    /// The boost never exceeds this value.
    public static let maxBoost: Double = 0.5

    private var clickTimes: [TimeInterval] = []

    public init() {}

    /// Clicks in the one-second window ending at the most recently recorded click.
    public var clicksInLastSecond: Int { clickTimes.count }

    /// Records a click and returns the current boost, 0 ... 0.5.
    ///
    /// One click is just a click (0); each additional click in the last
    /// second adds 0.1, capped at `maxBoost`.
    public mutating func record(at time: TimeInterval) -> Double {
        clickTimes.append(time)
        clickTimes.removeAll { time - $0 > Self.window }
        let clicks = Double(clicksInLastSecond)
        return min(Self.maxBoost, 0.1 * (clicks - 1))
    }
}
