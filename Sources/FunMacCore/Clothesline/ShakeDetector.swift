import CoreGraphics
import Foundation

/// Recognises a shake of the pointer during a drag: it swings back and forth
/// several times, quickly, and each swing covers enough distance. A gentle
/// drag never triggers it, so the piles stay hidden unless asked for.
public struct ShakeDetector: Sendable {
    /// Turning points must fall within this many seconds.
    public var window: TimeInterval = 0.8
    /// Each swing must cover at least this many points.
    public var swing: CGFloat = 60
    /// Turning points needed inside the window.
    public var turnsNeeded = 3

    private var anchorX: CGFloat?
    private var direction = 0
    private var turns: [TimeInterval] = []

    public init() {}

    /// Feeds the pointer's horizontal position at `time`. Returns true when a shake has happened.
    public mutating func add(x: CGFloat, at time: TimeInterval) -> Bool {
        guard let anchor = anchorX else {
            anchorX = x
            return false
        }
        let delta = x - anchor
        guard abs(delta) >= swing else { return false }
        let newDirection = delta > 0 ? 1 : -1
        if direction != 0 && newDirection != direction {
            turns.append(time)
        }
        direction = newDirection
        anchorX = x
        turns.removeAll { time - $0 > window }
        return turns.count >= turnsNeeded
    }

    /// Forgets the movement so far, for example when a new drag starts.
    public mutating func reset() {
        anchorX = nil
        direction = 0
        turns = []
    }
}
