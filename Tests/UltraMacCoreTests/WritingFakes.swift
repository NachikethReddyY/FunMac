import AppKit
import ApplicationServices
@testable import UltraMacCore

/// A handle that points at nothing in particular; equal to every other test handle.
func testHandle() -> AXHandle { AXHandle(AXUIElementCreateApplication(42)) }

@MainActor
final class FakeWritingChecker: WritingChecking {
    /// Keyed by the checked text.
    var results: [String: [WritingIssue]] = [:]
    var checked: [(String, Bool)] = []
    var ignored: [WritingIssue] = []
    var learned: [String] = []
    var ignoredWords: [String] = []

    func check(_ text: String, complete: Bool) async -> [WritingIssue] {
        checked.append((text, complete))
        return results[text] ?? []
    }
    func ignore(_ issue: WritingIssue, in text: String) { ignored.append(issue) }
    func learn(_ word: String) { learned.append(word) }
    func setIgnoredWords(_ words: [String]) { ignoredWords = words }
}

actor FakeWritingRewriter: WritingRewriting {
    var output: Result<String, RewriteFailure>
    var calls: [(String, RewriteTone)] = []
    var prewarms = 0

    init(output: Result<String, RewriteFailure> = .success("")) {
        self.output = output
    }

    func setOutput(_ output: Result<String, RewriteFailure>) { self.output = output }
    func prewarm() async { prewarms += 1 }
    func rewrite(_ text: String, tone: RewriteTone) async throws -> String {
        calls.append((text, tone))
        return try output.get()
    }
}

@MainActor
final class FakeFieldAccess: FieldAccessing {
    var isTrusted = true
    var snapshot: FieldSnapshot?
    /// The whole field.
    var fieldText = ""
    var rects: [TextSpan: CGRect] = [:]
    var replaceOutcome = ReplaceOutcome.replaced
    var textReads: [TextSpan] = []
    /// Span, expected text, replacement. `fieldText` is left for the test to change.
    var replaced: [(TextSpan, String, String)] = []

    func focusedField() async -> FieldSnapshot? { isTrusted ? snapshot : nil }

    func text(in field: FieldSnapshot, span: TextSpan) async -> String? {
        textReads.append(span)
        if field.isSecure || snapshot?.isSecure == true { return nil }
        return TextEdits.substring(fieldText, span)
    }

    func bounds(in field: FieldSnapshot, spans: [TextSpan]) async -> [TextSpan: CGRect] {
        rects.filter { spans.contains($0.key) }
    }

    func replace(_ span: TextSpan, expecting flagged: String, with replacement: String,
                 in field: FieldSnapshot) async -> ReplaceOutcome {
        replaced.append((span, flagged, replacement))
        return replaceOutcome
    }
}

@MainActor
final class FakeFieldObserver: FieldObserving {
    var handler: (@MainActor (FieldEvent) -> Void)?
    var starts = 0
    var stops = 0

    func start(_ handler: @escaping @MainActor (FieldEvent) -> Void) {
        starts += 1
        self.handler = handler
    }
    func stop() {
        stops += 1
        handler = nil
    }
    func send(_ event: FieldEvent) { handler?(event) }
}

@MainActor
final class FakeUnderlines: UnderlinePresenting {
    var shown: [[UnderlineMark]] = []
    var hides = 0

    func show(_ marks: [UnderlineMark]) { shown.append(marks) }
    func hide() { hides += 1 }
}

@MainActor
final class FakeCard: SuggestionCardPresenting {
    var isVisible = false
    var shown: [SuggestionCardContent] = []
    var anchors: [CGRect] = []
    var actions: SuggestionCardActions?
    var hides = 0

    func show(_ content: SuggestionCardContent, anchor: CGRect, actions: SuggestionCardActions) {
        shown.append(content)
        anchors.append(anchor)
        self.actions = actions
        isVisible = true
    }
    func hide() {
        hides += 1
        isVisible = false
    }
}

@MainActor
final class FakeWritingInserter: TextInserting {
    var snapshot: FocusSnapshot? = FocusSnapshot(pid: 42, bundleID: "com.apple.TextEdit", appName: "TextEdit")
    var inserted: [String] = []
    var replacing: [String?] = []
    var expected: [FocusSnapshot?] = []
    var outcome = InsertionOutcome.inserted
    var copied: [String] = []
    var selected: String?
    var selectionReads = 0
    var fieldText: String?

    func focus() -> FocusSnapshot? { snapshot }
    func insert(_ text: String, expecting target: FocusSnapshot?, replacing: String?, method: InsertionMethod, smartSpacing: Bool, restoreClipboard: Bool) async -> InsertionOutcome {
        expected.append(target)
        self.replacing.append(replacing)
        if outcome == .inserted { inserted.append(text) }
        return outcome
    }
    func copy(_ text: String) { copied.append(text) }
    /// Keeps `selection()` waiting until `releaseSelection()`.
    var holdsSelection = false
    private var held: CheckedContinuation<Void, Never>?
    func releaseSelection() {
        holdsSelection = false
        held?.resume()
        held = nil
    }
    func selection() async -> String? {
        selectionReads += 1
        if holdsSelection { await withCheckedContinuation { held = $0 } }
        return selected
    }
    func text(in field: AXHandle) -> String? { fieldText }
}
