import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct WritingPanelModelTests {
    private static let text = "Ths is a tset."
    private static let this = WritingIssue(kind: .spelling, span: TextSpan(location: 0, length: 3),
                                           flagged: "Ths", suggestions: ["This", "The"])
    private static let test = WritingIssue(kind: .spelling, span: TextSpan(location: 9, length: 4),
                                           flagged: "tset", suggestions: ["test"])

    @MainActor
    private final class Log {
        var replaced: [String] = []
        var copied: [String] = []
        var closes = 0
    }

    private let checker = FakeWritingChecker()
    private let log = Log()

    init() {
        checker.results[Self.text] = [Self.this, Self.test]
    }

    private func makeModel(
        original: String = text, problem: String? = nil, appName: String? = "Mail", canReplace: Bool = true,
        rewriter: (any WritingRewriting)? = nil, status: LocalModelStatus = .available,
        mode: WritingPanelModel.Mode = .check, timeout: Duration = .seconds(5),
        checker: (any WritingChecking)? = nil
    ) -> WritingPanelModel {
        let log = log
        return WritingPanelModel(
            original: original, problem: problem,
            target: .init(appName: appName, canReplace: canReplace),
            checker: checker ?? self.checker, rewriter: rewriter, modelStatus: { status },
            mode: mode, tone: .clearer, timeout: timeout,
            replace: { log.replaced.append($0) }, copy: { log.copied.append($0) },
            close: { log.closes += 1 }
        )
    }

    private func started() async -> WritingPanelModel {
        let model = makeModel()
        model.start()
        await model.checkTask?.value
        return model
    }

    @Test func startChecksCompletelyAndSelectsTheFirstIssue() async {
        let model = await started()
        #expect(checker.checked.map(\.0) == [Self.text])
        #expect(checker.checked.map(\.1) == [true])
        #expect(model.checkState == .done)
        #expect(model.selectedIssueID == Self.this.id)
        model.start()
        await model.checkTask?.value
        #expect(checker.checked.count == 1)
    }

    @Test func applyUpdatesTheDraftShiftsLaterIssuesAndSelectsTheNext() async {
        let model = await started()
        model.apply("This", to: Self.this.id)
        #expect(model.draft == "This is a tset.")
        #expect(model.hasChanges)
        #expect(model.issues.map(\.span) == [TextSpan(location: 10, length: 4)])
        #expect(model.selectedIssue?.flagged == "tset")
        model.applySuggestion(number: 2)
        #expect(model.draft == "This is a tset.")
        model.applySuggestion(number: 1)
        #expect(model.draft == "This is a test.")
        #expect(model.issues.isEmpty)
        #expect(model.selectedIssueID == nil)
    }

    @Test func selectionWrapsBothWays() async {
        let model = await started()
        model.selectNext()
        #expect(model.selectedIssueID == Self.test.id)
        model.selectNext()
        #expect(model.selectedIssueID == Self.this.id)
        model.selectPrevious()
        #expect(model.selectedIssueID == Self.test.id)
    }

    @Test func fixAllAppliesThenChecksAgain() async {
        let model = await started()
        model.fixAll()
        await model.checkTask?.value
        #expect(model.draft == "This is a test.")
        #expect(checker.checked.map(\.0) == [Self.text, "This is a test."])
        #expect(checker.checked.last?.1 == true)
        #expect(model.issues.isEmpty)
        #expect(model.checkState == .done)
    }

    @Test func ignoreAndLearnReachTheCheckerAndRemoveTheIssue() async {
        let model = await started()
        model.ignore(Self.this.id)
        #expect(checker.ignored == [Self.this])
        #expect(model.issues == [Self.test])
        #expect(model.selectedIssueID == Self.test.id)
        model.learn(Self.test.id)
        #expect(checker.learned == ["tset"])
        #expect(model.issues.isEmpty)
        #expect(model.draft == Self.text)
    }

    @Test func grammarIssuesAreNotLearned() async {
        let grammar = WritingIssue(kind: .grammar, span: TextSpan(location: 0, length: 3), flagged: "Ths")
        checker.results[Self.text] = [grammar]
        let model = await started()
        model.learn(grammar.id)
        #expect(checker.learned.isEmpty)
        #expect(model.issues == [grammar])
    }

    @Test func commitReplacesOrCopiesTheDraftThenCloses() async {
        let model = await started()
        model.apply("This", to: Self.this.id)
        model.commit()
        #expect(log.replaced == ["This is a tset."])
        #expect(log.copied.isEmpty)
        #expect(log.closes == 1)

        let copyOnly = makeModel(canReplace: false)
        copyOnly.commit()
        #expect(log.copied == [Self.text])
        #expect(log.replaced.count == 1)
        #expect(log.closes == 2)
    }

    @Test func commitWithNothingChangedOnlyCloses() async {
        let model = await started()
        model.commit()
        #expect(log.replaced.isEmpty && log.copied.isEmpty)
        #expect(log.closes == 1)
    }

    @Test func commitTitleFollowsTheTarget() {
        #expect(makeModel().commitTitle == "Replace in Mail")
        #expect(makeModel(appName: nil).commitTitle == "Replace")
        #expect(makeModel(canReplace: false).commitTitle == "Copy")
    }

    @Test func problemNeverCallsTheCheckerOrReplaces() async {
        let fake = FakeWritingRewriter()
        let model = makeModel(original: "", problem: "Select the text to check first.", rewriter: fake, mode: .rewrite)
        model.start()
        await model.checkTask?.value
        await model.rewriteTask?.value
        model.rewrite(.shorter)
        model.perform(.copy)
        model.perform(.commit)
        #expect(model.checkState == .problem("Select the text to check first."))
        #expect(checker.checked.isEmpty)
        #expect(await fake.calls.isEmpty)
        #expect(log.replaced.isEmpty && log.copied.isEmpty)
        #expect(log.closes == 1)
    }

    @Test func rewriteIsUnavailableWithoutARewriter() {
        let model = makeModel()
        model.rewrite(.shorter)
        guard case .unavailable(let message) = model.rewriteState else {
            Issue.record("expected unavailable, got \(model.rewriteState)")
            return
        }
        #expect(!message.isEmpty)
    }

    @Test(arguments: [LocalModelStatus.notEnabled, .notEligible, .notReady, .unsupportedSystem])
    func rewriteIsUnavailableWhenTheModelIs(status: LocalModelStatus) async {
        let fake = FakeWritingRewriter()
        let model = makeModel(rewriter: fake, status: status)
        model.mode = .rewrite
        #expect(model.rewriteState == .unavailable(WritingRewriters.message(for: status) ?? ""))
        model.rewrite(.formal)
        await model.rewriteTask?.value
        #expect(model.rewriteState == .unavailable(WritingRewriters.message(for: status) ?? ""))
        #expect(await fake.calls.isEmpty)
    }

    @Test func openingInRewriteModeRewritesAndUseThisChecksTheResult() async {
        let fake = FakeWritingRewriter(output: .success("This is a test."))
        let model = makeModel(rewriter: fake, mode: .rewrite)
        model.start()
        #expect(model.rewriteState == .working(.clearer))
        await model.rewriteTask?.value
        await model.checkTask?.value
        #expect(model.rewriteState == .result(.clearer, "This is a test."))
        #expect(model.draft == Self.text)
        model.useRewrite()
        await model.checkTask?.value
        #expect(model.draft == "This is a test.")
        #expect(model.mode == .check)
        #expect(model.rewriteState == .idle)
        #expect(checker.checked.last?.0 == "This is a test.")
    }

    @Test func commitAndCopyInRewriteModeUseTheResult() async {
        let fake = FakeWritingRewriter(output: .success("Better."))
        let model = makeModel(rewriter: fake)
        model.mode = .rewrite
        model.perform(.chooseTone(3))
        await model.rewriteTask?.value
        #expect(model.rewriteState == .result(.shorter, "Better."))
        model.copyCurrent()
        model.commit()
        #expect(log.copied == ["Better."])
        #expect(log.replaced == ["Better."])
    }

    @Test func fixingTheDraftDropsAnEarlierRewrite() async {
        let fake = FakeWritingRewriter(output: .success("Better."))
        let model = makeModel(rewriter: fake)
        model.start()
        await model.checkTask?.value
        model.rewrite(.clearer)
        await model.rewriteTask?.value
        model.apply("This", to: Self.this.id)
        #expect(model.rewriteState == .idle)
    }

    @Test func rewriteFailureShowsItsMessage() async {
        let fake = FakeWritingRewriter(output: .failure(RewriteFailure("No luck.")))
        let model = makeModel(rewriter: fake)
        model.rewrite(.friendlier)
        await model.rewriteTask?.value
        #expect(model.rewriteState == .failed("No luck."))
    }

    @Test func rewriteTimesOutEvenWhenTheModelIgnoresCancellation() async {
        let stuck = StuckRewriter()
        let model = makeModel(rewriter: stuck, timeout: .milliseconds(20))
        model.rewrite(.clearer)
        await waitUntil { model.rewriteState != .working(.clearer) }
        #expect(model.rewriteState == .failed(WritingPanelModel.timeoutMessage))
        await stuck.release()
        await model.rewriteTask?.value
        #expect(model.rewriteState == .failed(WritingPanelModel.timeoutMessage))
    }

    @Test func cancelDropsARunningRewrite() async {
        let stuck = StuckRewriter()
        let model = makeModel(rewriter: stuck)
        model.rewrite(.clearer)
        await waitUntil { await stuck.isWaiting }
        model.perform(.close)
        #expect(model.rewriteState == .idle)
        #expect(log.closes == 1)
        await stuck.release()
        await model.rewriteTask?.value
        #expect(model.rewriteState == .idle)
    }

    @Test func anOlderCheckFinishingLateIsIgnored() async {
        let held = HeldChecker()
        let rewriter = FakeWritingRewriter(output: .success("New text"))
        let model = makeModel(rewriter: rewriter, checker: held)
        model.start()
        let first = model.checkTask
        await waitUntil { held.waiting.count == 1 }
        // Using a rewrite starts a second check while the first is still running.
        model.rewrite(.clearer)
        await model.rewriteTask?.value
        model.useRewrite()
        await waitUntil { held.waiting.count == 2 }
        let newer = WritingIssue(kind: .spelling, span: TextSpan(location: 0, length: 3), flagged: "New")
        held.finish(1, with: [newer])
        await model.checkTask?.value
        held.finish(0, with: [Self.test])
        await first?.value
        #expect(model.issues == [newer])
        #expect(model.checkState == .done)
    }

    private func waitUntil(_ condition: () async -> Bool) async {
        for _ in 0..<500 {
            if await condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("timed out")
    }
}

/// Answers only when released, whether or not it was cancelled.
private actor StuckRewriter: WritingRewriting {
    private var continuation: CheckedContinuation<Void, Never>?
    var isWaiting: Bool { continuation != nil }
    func prewarm() async {}
    func rewrite(_ text: String, tone: RewriteTone) async throws -> String {
        await withCheckedContinuation { continuation = $0 }
        return "late"
    }
    func release() {
        continuation?.resume()
        continuation = nil
    }
}

/// Holds every check until the test answers it, in any order.
@MainActor
private final class HeldChecker: WritingChecking {
    var waiting: [CheckedContinuation<[WritingIssue], Never>?] = []
    func check(_ text: String, complete: Bool) async -> [WritingIssue] {
        await withCheckedContinuation { waiting.append($0) }
    }
    func finish(_ index: Int, with issues: [WritingIssue]) {
        waiting[index]?.resume(returning: issues)
        waiting[index] = nil
    }
    func ignore(_ issue: WritingIssue, in text: String) {}
    func learn(_ word: String) {}
    func setIgnoredWords(_ words: [String]) {}
}
