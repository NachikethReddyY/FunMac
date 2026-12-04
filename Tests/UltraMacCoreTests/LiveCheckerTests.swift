import Foundation
import Testing
@testable import UltraMacCore

@MainActor
struct LiveCheckerTests {
    private static let text = "Ths is a tset."
    private static let this = WritingIssue(kind: .spelling, span: TextSpan(location: 0, length: 3),
                                           flagged: "Ths", suggestions: ["This"])
    private static let test = WritingIssue(kind: .spelling, span: TextSpan(location: 9, length: 4),
                                           flagged: "tset", suggestions: ["test"])

    @MainActor
    private final class Clock {
        var time = ContinuousClock.now
    }

    private let store = WritingSettingsStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    private let checker = FakeWritingChecker()
    private let fields = FakeFieldAccess()
    private let observer = FakeFieldObserver()
    private let underlines = FakeUnderlines()
    private let card = FakeCard()
    private let inserter = FakeWritingInserter()
    private let clock = Clock()

    init() {
        fields.fieldText = Self.text
        fields.snapshot = Self.snapshot()
        fields.rects = [
            Self.this.span: CGRect(x: 0, y: 0, width: 20, height: 12),
            Self.test.span: CGRect(x: 60, y: 0, width: 24, height: 12),
        ]
        checker.results[Self.text] = [Self.this, Self.test]
    }

    private static func snapshot(bundleID: String = "com.apple.TextEdit", isSecure: Bool = false,
                                 visible: TextSpan? = nil, caret: Int = 6) -> FieldSnapshot {
        FieldSnapshot(pid: 42, bundleID: bundleID, appName: "TextEdit", field: testHandle(), isSecure: isSecure,
                      kind: .text, length: text.utf16.count, visible: visible,
                      selection: TextSpan(location: caret, length: 0))
    }

    private func makeChecker(checker other: (any WritingChecking)? = nil) -> LiveChecker {
        let clock = clock
        return LiveChecker(settings: store, checker: other ?? checker, fields: fields, observer: observer,
                           underlines: underlines, card: card, inserter: inserter,
                           now: { clock.time }, sleep: { _ in })
    }

    /// Started, with the first check finished.
    private func started() async -> LiveChecker {
        let live = makeChecker()
        live.start()
        await live.pending?.value
        return live
    }

    private func moveCaret(to offset: Int, _ live: LiveChecker) async {
        fields.snapshot = Self.snapshot(caret: offset)
        observer.send(.selectionChanged)
        await live.selectionTask?.value
    }

    private func withCard() async -> LiveChecker {
        let live = await started()
        await moveCaret(to: 10, live)
        return live
    }

    private func apply(_ outcome: ReplaceOutcome) async -> LiveChecker {
        let live = await withCard()
        fields.replaceOutcome = outcome
        card.actions?.apply("test")
        await live.applyTask?.value
        await live.pending?.value
        return live
    }

    @Test func aSecureFieldIsNeverRead() async {
        fields.snapshot = Self.snapshot(isSecure: true)
        _ = await started()
        #expect(fields.textReads.isEmpty)
        #expect(checker.checked.isEmpty)
        #expect(underlines.shown.isEmpty)
        #expect(underlines.hides > 0)
    }

    @Test(arguments: ["com.1password.1password", "com.apple.Terminal"])
    func blockedAppsAndTerminalsAreNotRead(bundleID: String) async {
        fields.snapshot = Self.snapshot(bundleID: bundleID)
        _ = await started()
        #expect(fields.textReads.isEmpty)
        #expect(checker.checked.isEmpty)
        #expect(underlines.shown.isEmpty)
    }

    @Test func aValueChangeHidesThenShowsMarksInFieldCoordinates() async {
        let live = await started()
        // Only "a tset." is visible, from offset 7.
        fields.snapshot = Self.snapshot(visible: TextSpan(location: 7, length: 7))
        let inWindow = WritingIssue(kind: .spelling, span: TextSpan(location: 2, length: 4),
                                    flagged: "tset", suggestions: ["test"])
        checker.results = ["a tset.": [inWindow]]
        let hides = underlines.hides
        let shows = underlines.shown.count
        observer.send(.valueChanged)
        #expect(underlines.hides == hides + 1)
        #expect(underlines.shown.count == shows)
        await live.pending?.value
        #expect(underlines.shown.last?.map(\.rect) == [fields.rects[Self.test.span]!])
        #expect(underlines.shown.last?.map(\.id) == [Self.test.id])
        #expect(checker.checked.last?.1 == false)
    }

    @Test func theWordBeingTypedIsLeftAloneOnlyWhileTyping() async {
        let live = await started()
        fields.snapshot = Self.snapshot(caret: 13)
        observer.send(.valueChanged)
        await live.pending?.value
        #expect(underlines.shown.last?.map(\.id) == [Self.this.id])
        clock.time += .seconds(5)
        observer.send(.scrolled)
        await live.pending?.value
        #expect(underlines.shown.last?.count == 2)
    }

    @Test func onlyTheNewestCheckIsShown() async {
        let gated = GatedChecker()
        let live = makeChecker(checker: gated)
        live.start()
        await gated.waitForCalls(1)
        let first = live.pending
        fields.fieldText = "Ths is a test."
        observer.send(.valueChanged)
        let second = live.pending
        // One request at a time: the newer check waits for the older one.
        for _ in 0..<20 { await Task.yield() }
        #expect(gated.texts.count == 1)
        gated.finish([Self.test])
        await first?.value
        #expect(underlines.shown.isEmpty)
        await gated.waitForCalls(2)
        gated.finish([Self.this])
        await second?.value
        #expect(gated.texts == [Self.text, "Ths is a test."])
        #expect(underlines.shown.map { $0.map(\.id) } == [[Self.this.id]])
    }

    @Test func turningUnderlinesOnStartsTheObserver() async {
        store.update { $0.underlineAsYouType = false }
        let live = makeChecker()
        store.onChange = { [weak live] _ in live?.settingsChanged() }
        live.start()
        #expect(observer.starts == 0)
        #expect(!live.isRunning)
        store.update { $0.underlineAsYouType = true }
        #expect(observer.starts == 1)
        await live.pending?.value
        #expect(underlines.shown.last?.count == 2)
        store.update { $0.underlineAsYouType = false }
        #expect(observer.stops == 1)
        #expect(!live.isRunning)
    }

    @Test func theCardFollowsTheCaret() async {
        let live = await withCard()
        #expect(card.shown.map(\.issue) == [Self.test])
        #expect(card.anchors == [fields.rects[Self.test.span]!])
        #expect(card.isVisible)
        await moveCaret(to: 6, live)
        #expect(!card.isVisible)
    }

    @Test func aSelectionChangeRightAfterAnEditIsIgnored() async {
        let live = await started()
        observer.send(.valueChanged)
        await live.pending?.value
        await moveCaret(to: 10, live)
        #expect(card.shown.isEmpty)
        clock.time += .milliseconds(200)
        await moveCaret(to: 10, live)
        #expect(card.shown.count == 1)
    }

    @Test func aSelectionChangeThatScrolledChecksAgain() async {
        let live = await withCard()
        let hides = underlines.hides
        fields.snapshot = Self.snapshot(visible: TextSpan(location: 7, length: 7), caret: 10)
        checker.results = [:]
        observer.send(.selectionChanged)
        await live.selectionTask?.value
        #expect(!card.isVisible)
        #expect(underlines.hides > hides)
        await live.pending?.value
        #expect(checker.checked.map(\.0) == [Self.text, "a tset."])
    }

    @Test func losingTheFieldHidesEverything() async {
        let live = await withCard()
        let hides = underlines.hides
        fields.snapshot = nil
        observer.send(.selectionChanged)
        await live.selectionTask?.value
        #expect(!card.isVisible)
        #expect(underlines.hides > hides)
    }

    @Test func applyThroughAccessibilityDoesNotPaste() async {
        _ = await apply(.replaced)
        #expect(fields.replaced.map(\.0) == [Self.test.span])
        #expect(fields.replaced.map(\.2) == ["test"])
        #expect(inserter.inserted.isEmpty)
        #expect(checker.checked.count == 2)
        #expect(!card.isVisible)
    }

    @Test func applyPastesOverASelectionOnce() async {
        _ = await apply(.selectedOnly)
        #expect(inserter.inserted == ["test"])
        #expect(inserter.replacing == ["tset"])
        #expect(inserter.expected == [nil])
        #expect(checker.checked.count == 2)
    }

    @Test(arguments: [ReplaceOutcome.stale, .failed])
    func applyThatCannotBeConfirmedNeverPastes(outcome: ReplaceOutcome) async {
        _ = await apply(outcome)
        #expect(inserter.replacing.isEmpty)
        #expect(checker.checked.count == 2)
    }

    @Test func ignoreRemembersTheWordAndChecksAgain() async {
        let live = await withCard()
        card.actions?.ignore()
        await live.pending?.value
        #expect(checker.ignored.map(\.flagged) == ["tset"])
        #expect(store.ignoredWords == ["tset"])
        #expect(checker.checked.count == 2)
    }

    @Test func learnAddsTheWordAndChecksAgain() async {
        let live = await withCard()
        card.actions?.learn()
        await live.pending?.value
        #expect(checker.learned == ["tset"])
        #expect(checker.checked.count == 2)
    }

    @Test func neverInAppExcludesTheApp() async {
        let live = await withCard()
        store.onChange = { [weak live] _ in live?.settingsChanged() }
        card.actions?.neverInApp()
        await live.pending?.value
        #expect(store.value.excludedBundleIDs == ["com.apple.TextEdit"])
        #expect(checker.checked.count == 1)
        #expect(!card.isVisible)
    }

    @Test func stopHidesAndStopsEverything() async {
        let live = await withCard()
        let hides = underlines.hides
        live.stop()
        #expect(observer.stops == 1)
        #expect(underlines.hides > hides)
        #expect(!card.isVisible)
        #expect(!live.isRunning)
        card.actions?.apply("test")
        #expect(fields.replaced.isEmpty)
    }

    @Test func startWithoutTrustDoesNothingUntilAllowed() async {
        fields.isTrusted = false
        let live = makeChecker()
        live.start()
        #expect(!live.isRunning)
        #expect(observer.starts == 0)
        #expect(live.pending == nil)
        fields.isTrusted = true
        live.start()
        await live.pending?.value
        #expect(observer.starts == 1)
        #expect(underlines.shown.last?.count == 2)
    }

    @Test func startRestoresIgnoredWords() async {
        store.addIgnoredWord("Ultra")
        _ = await started()
        #expect(checker.ignoredWords == ["Ultra"])
    }
}

/// Holds every check until the test finishes it.
@MainActor
private final class GatedChecker: WritingChecking {
    var texts: [String] = []
    private var waiting: [CheckedContinuation<[WritingIssue], Never>] = []

    func check(_ text: String, complete: Bool) async -> [WritingIssue] {
        texts.append(text)
        return await withCheckedContinuation { waiting.append($0) }
    }
    func waitForCalls(_ count: Int) async {
        while texts.count < count { await Task.yield() }
    }
    func finish(_ issues: [WritingIssue]) { waiting.removeFirst().resume(returning: issues) }
    func ignore(_ issue: WritingIssue, in text: String) {}
    func learn(_ word: String) {}
    func setIgnoredWords(_ words: [String]) {}
}
