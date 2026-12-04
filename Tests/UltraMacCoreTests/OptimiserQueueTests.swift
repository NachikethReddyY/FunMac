import Foundation
import Testing
@testable import UltraMacCore

@Suite struct OptimiserQueueTests {
    /// Records which jobs ran and how many ran at once.
    private actor Recorder {
        private(set) var ran: [String] = []
        private(set) var most = 0
        private var current = 0

        func work(_ job: OptimiserJob, for duration: Duration) async {
            current += 1
            most = max(most, current)
            try? await Task.sleep(for: duration)
            current -= 1
            ran.append(job.path)
        }
    }

    private final class Switch: @unchecked Sendable {
        private let lock = NSLock()
        private var value: PowerConstraint?
        init(_ value: PowerConstraint?) { self.value = value }
        var constraint: PowerConstraint? {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private func queue(
        _ recorder: Recorder,
        maxConcurrent: Int = 3,
        overflowDelay: Duration = .milliseconds(50),
        power: Switch = Switch(nil)
    ) -> OptimiserQueue {
        OptimiserQueue(maxConcurrent: maxConcurrent, overflowDelay: overflowDelay, constraint: { power.constraint }) {
            await recorder.work($0, for: .milliseconds(20))
        }
    }

    private func jobs(_ count: Int, prefix: String = "f", backlog: Bool = false, overflow: Bool = false) -> [OptimiserJob] {
        let rule = UUID()
        return (0..<count).map { OptimiserJob(path: "/tmp/\(prefix)\($0)", ruleID: rule, isBacklog: backlog, isOverflow: overflow) }
    }

    private func drain(_ queue: OptimiserQueue) async throws {
        for _ in 0..<500 {
            if await queue.count == 0 { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("the queue did not empty")
    }

    @Test func neverRunsMoreThanTheLimit() async throws {
        let recorder = Recorder()
        let queue = queue(recorder)
        await queue.enqueue(jobs(20))
        try await drain(queue)
        #expect(await recorder.ran.count == 20)
        #expect(await recorder.most == 3)
    }

    @Test func aPathIsQueuedOnce() async throws {
        let recorder = Recorder()
        let queue = queue(recorder, maxConcurrent: 1)
        await queue.enqueue(jobs(3))
        await queue.enqueue(jobs(3))
        try await drain(queue)
        #expect(await recorder.ran.sorted() == ["/tmp/f0", "/tmp/f1", "/tmp/f2"])
    }

    @Test func overflowIsDelayedAndNotDropped() async throws {
        let recorder = Recorder()
        let queue = queue(recorder, overflowDelay: .milliseconds(80))
        let started = ContinuousClock.now
        await queue.enqueue(jobs(3, prefix: "late", overflow: true) + jobs(2, prefix: "soon"))
        try await drain(queue)
        let ran = await recorder.ran
        #expect(ran.count == 5)
        #expect(Set(ran.prefix(2)) == ["/tmp/soon0", "/tmp/soon1"])
        // One at a time, each after its own pause.
        #expect(ContinuousClock.now - started >= .milliseconds(240))
    }

    @Test func constrainedRunsOneAtATimeAndHoldsBacklog() async throws {
        let recorder = Recorder()
        let power = Switch(.lowPowerMode)
        let queue = queue(recorder, power: power)
        await queue.enqueue(jobs(3, prefix: "old", backlog: true) + jobs(3, prefix: "new"))
        try await Task.sleep(for: .milliseconds(400))
        #expect(await recorder.ran.count == 3)
        #expect(await recorder.most == 1)
        #expect(await queue.count == 3)

        power.constraint = nil
        await queue.reevaluate()
        try await drain(queue)
        #expect(await recorder.ran.count == 6)
    }

    @Test func pausingHoldsJobsAndRemovingForgetsThem() async throws {
        let recorder = Recorder()
        let queue = queue(recorder)
        await queue.setPaused(true)
        let kept = jobs(2, prefix: "kept")
        let removed = jobs(2, prefix: "removed")
        await queue.enqueue(kept + removed)
        try await Task.sleep(for: .milliseconds(100))
        #expect(await recorder.ran.isEmpty)
        await queue.removeWaiting(ruleID: removed[0].ruleID)
        await queue.setPaused(false)
        try await drain(queue)
        #expect(await recorder.ran.sorted() == ["/tmp/kept0", "/tmp/kept1"])
    }
}
