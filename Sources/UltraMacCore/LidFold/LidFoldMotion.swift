import Foundation

struct LidFoldMotion {
    private(set) var progress = 0.0
    private(set) var target = 0.0
    private var lastSample: TimeInterval?
    private var timeSinceMovement = 0.0
    private var velocity = 0.0

    var isFlat: Bool { progress == 0 && target == 0 }

    mutating func record(_ reading: Double, at time: TimeInterval) {
        let change = reading - target
        guard change != 0 else { return }
        let elapsed = lastSample.map { time - $0 } ?? .infinity
        if elapsed > 0 && elapsed < 0.16 {
            let speed = min(max(change / max(elapsed, 0.018), -7), 7)
            velocity = speed * velocity < 0 ? speed : 0.4 * velocity + 0.6 * speed
        } else {
            velocity = 0
        }
        target = reading
        lastSample = time
        timeSinceMovement = 0
    }

    mutating func advance(by elapsed: TimeInterval) -> Double {
        let interval = min(max(elapsed, 0), 1.0 / 30)
        timeSinceMovement += max(elapsed, 0)
        // Briefly carry motion between sensor reports. A parked lid always settles at its measured angle.
        let momentum = velocity * max(0, 1 - timeSinceMovement / 0.09)
        let lead = target > 0 && target < 1 ? min(max(momentum * 0.022, -0.028), 0.028) : 0
        let destination = min(max(target + lead, 0), 1)
        let timeConstant = 0.065 / (1 + 0.29 * abs(momentum))
        let change = (destination - progress) * (1 - exp(-interval / timeConstant))
        let maximumStep = interval * (3.3 + 0.7 * abs(momentum))
        progress += min(max(change, -maximumStep), maximumStep)
        if lead == 0 && abs(progress - target) < 0.001 { progress = target }
        return progress
    }

    static func progress(forAngle angle: Double, openAngle: Double) -> Double {
        let effectStart = openAngle - 2
        return min(1, max(0, (effectStart - angle) / (effectStart - 10)))
    }
}
