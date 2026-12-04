# Spelling and grammar checker: implementation plan

Date: 2026-12-04. Branch: `feat/writing-checker`. One PR.

This covers the TODO.md item "Spelling and grammar checker (Grammarly across the Mac)":

- Check spelling and grammar as I type, or on selected text, in any app.
- Underline mistakes, suggest fixes, apply one with a click, and offer rewrites for clarity and tone.

The project's rules still hold: it is free, it is our own code, there is no account, and nothing leaves the Mac.

Each work package (W0–W8) is written so that someone with **no other context** can build it. Read "Rules for every package" first, then only your own package.

---

## What ships in this PR

1. **Check Writing (⌃⌥G).** This works in any app where text can be selected.
   - It reads the selection through Accessibility, or by copying it if that fails (`SystemTextInserter.selection()`, already in the repo).
   - A floating panel shows the text with its mistakes underlined, and a list of issues with suggestions.
   - One click applies a suggestion. **Fix All** applies the first suggestion for every issue.
   - **Replace in ‹App›** (Return) pastes the corrected text over the selection and keeps the clipboard.
2. **Rewrite Selection (⌃⌥R).** This opens the same panel on its Rewrite tab.
   - Tones: Proofread, Clearer, Shorter, Friendlier, More Formal, More Confident.
   - Rewrites come from Apple's on-device model (Foundation Models, macOS 26 and later). The panel only offers the tab when the model is available.
   - A rewrite is always shown first. It is never applied without the person pressing a button.
3. **Underlines as you type.** This works in apps that expose their text, and the size of the text's bounds, through Accessibility (Cocoa apps, Safari, and Chromium apps whose Accessibility tree is already on).
   - Red squiggles mark spelling and green squiggles mark grammar, drawn in a click-through overlay.
   - Moving the caret into an underlined word (for example by clicking it) shows a small card with suggestions. Clicking one replaces the word in place.
   - The card also offers **Ignore**, **Add to Dictionary** and **Don't Check in ‹App›**.
4. A **Spelling & Grammar** feature in the catalog (category Keyboard, off by default) with its own settings page.

## Deferred (not in this PR)

- **Hotkey with nothing selected.** Selecting the whole field automatically is not done; the panel says "Select the text to check first."
- **Underlines without usable Accessibility.** No underlines in Electron apps whose tree is off (we do not force `AXManualAccessibility` while typing, because it makes Chromium build its whole tree and costs CPU), Google Docs (canvas), Java apps, terminals, or code editors. A Vision/OCR fallback that finds word positions on screen is deferred. The ⌃⌥G panel works in all of these.
- **Clicking the squiggle itself.** Hit-testing the overlay is not done. The card appears when the caret lands in the word, which is what a click does anyway.
- **Squiggles that follow scrolling.** Underlines hide while scrolling, typing or moving the window, and come back after the pause.
- **Longer rewrites.** Over 4,000 characters (chunking) and streaming rewrites are deferred.
- **Style checks beyond what macOS gives.** Passive voice, wordiness, a readability score and tone detection are deferred.
- **Other entry points.** A Services-menu entry, App Intents, and per-app tone presets are deferred.
- **Double underlines.** Duplicate squiggles in apps that already check spelling (TextEdit, Mail, browsers) stay. The person can turn off "Spelling" underlines or exclude the app.
- **Grammar "Ignore" on macOS 15–26.** It lasts only for the session; it is permanent only through `ignoreGrammarRange` on macOS 27.

---

## Rules for every package

- **Repo and language.** Use this worktree. It is a Swift package for macOS 15 and later in Swift 6 language mode (strict concurrency). Code goes in `Sources/UltraMacCore/Writing/` (new folder). Tests use **Swift Testing** (`import Testing`, `@Test`, `#expect`) in `Tests/UltraMacCoreTests`.
- **File ownership.** Edit only the files your package owns (see the table below). Packages in the same wave run at the same time in **one shared checkout**. If you need a change in a file you do not own, stop and write it under "Handoff notes" in your report. **Do not edit `WritingTypes.swift` or `TextEdits.swift` after W0.** They are the contract between packages.
- **Keep the tree compiling.** Write new files whole. If `swift build` fails in a file you do not own, another package is mid-edit: wait a minute and retry.
- **Build and test.** Build with `swift build`. While working, run `swift test --filter <YourSuite>`; run `swift test` once at the end. SwiftPM locks `.build`, so waiting for another package's build is normal.
- **Git and dependencies.** Do **not** commit, stage or unstage anything. No new package dependencies. `Package.swift`, `scripts/build.sh` and `Resources/Info.plist` are not edited.
- **UI.** Follow `docs/INTERFACE.md`: standard controls, system colours and text styles, title-style capitals for menus, buttons and headings, sentence-style for setting names, and an ellipsis only when more input is needed. Destructive actions ask first (`Confirm.destructive`) and are never the default button.
- **Settings keys.** Use the prefix `funmac.writing.` so "Delete its data" in the hub removes them.
- **Privacy rules. These are hard rules; a reviewer rejects any violation.**
  1. Never read the text of a secure field. That means: `kAXSubroleAttribute == kAXSecureTextFieldSubrole`, `IsSecureEventInputEnabled()` is true, or the front app is on the blocked list. Check this **before** any text read, and again inside every read.
  2. Do not log, print, save or cache text, words, ranges or suggestions anywhere: no `Logger`, `print`, `os_log`, files, or `UserDefaults` other than the ignored-words list the person builds. Drop text when the field, app or module changes, and when the module stops.
  3. Rewrites use `SystemLanguageModel` only. **Never use `PrivateCloudComputeLanguageModel`** (it is in the macOS 27 SDK and sends text off the device), and never use any network API.
  4. Spelling and grammar use `NSSpellChecker` (the AppleSpell service on the Mac) only.
- **Report.** End your report with: files changed, tests added, test result, anything not done, and handoff notes.

---

## What exists today (reuse, do not rewrite)

- **`Dictation/Input/TextInserter.swift`.** `TextInserting` / `SystemTextInserter` provide:
  - `focus() -> FocusSnapshot?`: front app, window, field, `isSecure`, `selectedText`, `isEditable`. It also sets `AXManualAccessibility` for Electron.
  - `selection() async -> String?`: the AX selection, or ⌘C with the clipboard restored.
  - `insert(_:expecting:replacing:method:smartSpacing:restoreClipboard:)`: pastes, marks the paste transient so clipboard history skips it, restores the clipboard, and refuses if the app, window or selection changed.
  - `copy(_:)`.
  - Also there: `AXHandle` (`@unchecked Sendable`, compared with `CFEqual`; its `init(_:)` is internal) and the `SyntheticEvent` marker.
- **`Emoji/EmojiPanelController.swift`.** The pattern for a floating, non-activating, borderless panel with popover material that closes when it loses key, plus a local key monitor and "close, `NSApp.deactivate()`, wait 150 ms, paste". `KeyablePanel` is in `Clipboard/ClipboardPopupController.swift`. `NSPanel.centreOnPointerScreen(minimumSize:)` is in `UI/PanelPlacement.swift`.
- **`Screenshot/LocalSummarizer.swift`.** `LocalModelStatus.current` (`.available`, `.notEnabled`, `.notEligible`, `.notReady`, `.unsupportedSystem`) gates the on-device model.
- **`Dictation/Refine/AppleRefiner.swift`.** The pattern for `SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)`, a fresh session per request, and `edit(selection:instruction:)`.
- **`Dictation/Text/CleanupGuard.swift`.** `CleanupGuard.rejection(raw:cleaned:allowRewrite:)` rejects "Sure, here's…" replies, empty output and runaway output.
- **`Emoji/EmojiSuggester.swift`.** The `@Generable` / `@Guide` pattern and the availability-gated factory (`EmojiSuggestions.makeDefault()`).
- **`Optimiser/Dashboard/PermissionStatus.swift`.** `PermissionKind.accessibility.request()` asks for Accessibility only when a button is pressed.
- **Modules.** `Module/FunModule.swift` (`FunModule`, `FunAction`, `KeyCombo`, `ModuleCategory`) and `Module/ModuleCatalog.swift`. The registry and status menu pick up a module's `actions` and `defaultShortcut` automatically; `AppDelegate` needs no change.
- **Shortcuts already taken.**
  - ⌃⌥: P, T, E, Z, M, V, `.`, `,`
  - ⌃⌥⇧: the screenshot keys
  - ⌘⇧V
  - **⌃⌥G (keyCode 5) and ⌃⌥R (keyCode 15) are free.**

## API facts checked on this Mac (Swift 6.4.2, MacOSX27.2.sdk, macOS 27.2.1)

- **Spell checker basics.** `NSSpellChecker.uniqueSpellDocumentTag()`, `check(_:range:types:options:inSpellDocumentWithTag:orthography:wordCount:)` and `requestChecking(of:range:types:options:inSpellDocumentWithTag:completionHandler:)` exist (macOS 10.6), as do `guesses(forWordRange:in:language:inSpellDocumentWithTag:)` (10.6) and `ignoreWord`, `setIgnoredWords`, `learnWord`, `unlearnWord` and `closeSpellDocument(withTag:)`. The class is not marked `@MainActor`; we use it from the main actor only, as `CorrectionLearner.isOrdinaryWord` already does.
- **macOS 27 only.** `ignoreGrammarRange(_:inSentence:inSpellDocumentWithTag:)` and the option key `NSTextCheckingWaitForAllGrammarCheckingResultsKey`. In Swift the key type is `NSSpellChecker.OptionKey` (from the API notes). The member is expected to be `.waitForAllGrammarCheckingResults`; check that it compiles. Gate both with `#available(macOS 27.0, *)`.
- **Grammar details.** Keys are `NSGrammarRange` (an `NSValue` holding an `NSRange` **relative to the sentence**), `NSGrammarUserDescription` and `NSGrammarCorrections` (`[String]`).
- **Accessibility constants all exist.** `kAXBoundsForRangeParameterizedAttribute`, `kAXStringForRangeParameterizedAttribute`, `kAXVisibleCharacterRangeAttribute`, `kAXNumberOfCharactersAttribute`, `kAXSelectedTextRangeAttribute`, `kAXSelectedTextAttribute`, `kAXValueChangedNotification`, `kAXSelectedTextChangedNotification`, `kAXFocusedUIElementChangedNotification` and `AXObserverAddNotification`.
- **Foundation Models.**
  - `SystemLanguageModel`, `.permissiveContentTransformations` and `contextSize` (back-deployed) are macOS 26.
  - `GenerationOptions(sampling:)` is **deprecated** in favour of `samplingMode:` (back-deployed). **Use `GenerationOptions(temperature:maximumResponseTokens:)`**, which avoids both names.
  - `LanguageModelSession.GenerationError` is deprecated in 27 (replaced by `LanguageModelError`, which is 27 only). **Do not switch on error cases**; map every thrown error to one message.
- **Not verified, and only checkable in the running app.** These are listed again under "Manual checks":
  - which apps allow setting `kAXSelectedTextAttribute`;
  - which apps report `AXVisibleCharacterRange` and real bounds;
  - whether `AXValueChanged` fires in Chromium;
  - how fast the grammar checker's quick results are;
  - whether a SwiftUI button in a non-key panel takes the first click;
  - whether applying a fix through Accessibility can be undone in the target app.

---

## Decisions

- **Module.** ID `writing`, name **Spelling & Grammar**, symbol `textformat.abc.dottedunderline`, category `.keyboard`, `enabledByDefault = false` (it needs Accessibility). Summary: "Underlines spelling and grammar mistakes as you type and fixes them in one click. Check or rewrite selected text in any app with Apple Intelligence. Nothing leaves this Mac."
- **Actions.** "Check Spelling & Grammar" (⌃⌥G, `text.badge.checkmark`), "Rewrite Selection" (⌃⌥R, `sparkles`), and "Pause Underlines" / "Resume Underlines" (no shortcut; the title follows the setting).
- **Underlines while typing are on by default** once the feature is enabled, because the feature itself is opt-in.
- **Character limits.** Live checks read **at most 4,000 UTF-16 units**: the visible range, or a window around the caret. Panel checks: 20,000. Rewrites: 4,000.
- **Debounce and cost.** Checks run 700 ms after the last edit (a setting) with one check in flight; newer events cancel older work through a generation counter. All Accessibility calls run on one serial background queue with a 0.15 s messaging timeout. **No timers when idle.**
- **Scope of observation.** Only the front app is observed; the AXObserver is rebuilt when the active app changes. Ultra Mac itself is never observed.
- **App rules.** Password managers are **blocked**: nothing is read, not even by the hotkey. Terminals are **copy-only**: there are no underlines and the panel offers Copy, not Replace. Code editors get no underlines, but the panel works fully.
- **Applying a fix in place.** First check that the text at the range still equals the flagged word, then set the selected range. Then either set `kAXSelectedTextAttribute` and confirm by reading it back, or, if that is not supported, paste over the selection with `insert(replacing:)`. Never paste if a change could not be ruled out, so a fix is never inserted twice.
- **The suggestion card does not take keyboard focus,** so the app being typed in keeps its caret.
- **Overlay windows** are click-through, use `sharingType = .none`, and draw no shadow.

---

## Waves, packages and file ownership

| Wave | Package | Model | Owns (exclusive) |
| --- | --- | --- | --- |
| 0 | W0 Contracts | Sonnet | `Writing/WritingTypes.swift`, `Writing/TextEdits.swift`; tests `WritingFakes.swift`, `WritingTypesTests.swift`, `TextEditsTests.swift` |
| 1 | W1 Checker | Sonnet | `Writing/Check/SpellingGrammarChecker.swift`, `Writing/Check/GrammarDetails.swift`, `Writing/Check/SpellingNoise.swift`; tests `SpellingGrammarCheckerTests.swift`, `GrammarDetailsTests.swift` |
| 1 | W2 Rewriter | Sonnet | `Writing/Rewrite/RewritePrompt.swift`, `Writing/Rewrite/AppleWritingRewriter.swift`; test `RewritePromptTests.swift` |
| 1 | W3 Accessibility | Sonnet | `Writing/Accessibility/ScreenSpace.swift`, `Writing/Accessibility/AXFieldAccess.swift`, `Writing/Accessibility/FocusObserver.swift`; test `ScreenSpaceTests.swift` |
| 1 | W4 Rules and settings | Haiku | `Writing/Live/WritingSettingsStore.swift`, `Writing/Live/WritingAppRules.swift`, `Writing/Live/CheckWindow.swift`; tests `WritingSettingsTests.swift`, `WritingAppRulesTests.swift`, `CheckWindowTests.swift` |
| 1 | W5 Selection panel | Sonnet | `Writing/Panel/WritingPanelModel.swift`, `Writing/Panel/WritingPanelView.swift`, `Writing/Panel/WritingPanelController.swift`, `Writing/Panel/WritingKeyCommand.swift`; tests `WritingPanelModelTests.swift`, `WritingKeyCommandTests.swift` |
| 1 | W6 Overlay and card | Sonnet | `Writing/Overlay/Squiggle.swift`, `Writing/Overlay/UnderlineOverlay.swift`, `Writing/Overlay/SuggestionCard.swift`; tests `SquiggleTests.swift`, `CardPlacementTests.swift` |
| 2 | W7 Live checker and module | Sonnet | `Writing/Live/LiveChecker.swift`, `Writing/WritingModule.swift`, `Writing/WritingSettingsView.swift`; tests `LiveCheckerTests.swift`, `WritingModuleTests.swift` |
| 3 | W8 Integration and docs | Haiku | `Module/ModuleCatalog.swift`, `Tests/UltraMacCoreTests/ModuleCatalogTests.swift`, `Optimiser/Dashboard/PermissionStatus.swift` (the accessibility `reason` string only), `TODO.md`, `README.md`, `docs/INTERFACE.md` |

All paths are under `Sources/UltraMacCore/` unless they start with `Tests/`. Test files are in `Tests/UltraMacCoreTests/`.

**Order:**

- **W0 runs alone first.** It is small and defines every seam.
- **W1–W6 run in parallel.** Their files do not overlap, and they depend only on W0's types, the existing code, and (for W5) each other's **protocols**, never each other's concrete types.
- **W7 needs W1–W6 merged in the checkout.** It wires the concrete types.
- **W8 runs last.**

Nobody edits `StatusMenu.swift`, `AppDelegate.swift`, `SettingsPanes.swift`, `TextInserter.swift` or any Emoji file.

---

## W0 — Contracts (wave 0, Sonnet)

**Goal.** Shared value types and protocols, plus pure text-edit helpers, so W1–W7 can work without talking to each other. No system calls.

### `Writing/WritingTypes.swift` (all public; write exactly these names)

```swift
import AppKit
import Foundation

/// A range in UTF-16 code units, the unit NSString, NSSpellChecker and Accessibility use.
public struct TextSpan: Hashable, Sendable, Codable {
    public var location: Int
    public var length: Int
    public init(location: Int, length: Int)
    public init(_ range: NSRange)
    public var end: Int { location + length }
    public var nsRange: NSRange { NSRange(location: location, length: length) }
    /// A caret at `offset` is in or touching the span: location...end.
    public func touches(_ offset: Int) -> Bool
    /// Shares at least one code unit. Zero-length spans never intersect.
    public func intersects(_ other: TextSpan) -> Bool
    public func shifted(by delta: Int) -> TextSpan
}

public enum IssueKind: String, Sendable, Codable, CaseIterable { case spelling, grammar }

public struct WritingIssue: Identifiable, Hashable, Sendable {
    public var kind: IssueKind
    /// In the coordinates of the string that was checked (callers may shift it).
    public var span: TextSpan
    /// The text at `span` when checked. Used to detect stale fixes.
    public var flagged: String
    /// Grammar: the checker's description. Spelling: nil.
    public var message: String?
    /// Best first, at most `WritingLimits.maxSuggestions`. May be empty.
    public var suggestions: [String]
    /// Grammar only: the whole sentence the issue sits in, same coordinates as `span`.
    public var sentence: TextSpan?
    public var id: String { "\(kind.rawValue)-\(span.location)-\(span.length)-\(flagged)" }
    public init(kind: IssueKind, span: TextSpan, flagged: String, message: String? = nil,
                suggestions: [String] = [], sentence: TextSpan? = nil)
}

public enum WritingLimits {
    public static let liveCharacters = 4_000
    public static let selectionCharacters = 20_000
    public static let rewriteCharacters = 4_000
    public static let maxLiveIssues = 60
    public static let maxSuggestions = 5
}

// MARK: Checking

@MainActor
public protocol WritingChecking: AnyObject {
    /// Spelling and grammar issues in `text`, sorted by location.
    /// `complete` waits for every grammar result (panel); false returns quick results (as you type).
    /// Never throws; returns [] on failure or timeout.
    func check(_ text: String, complete: Bool) async -> [WritingIssue]
    /// Stops flagging this issue for the rest of the session. `text` is the string it was found in.
    func ignore(_ issue: WritingIssue, in text: String)
    /// Adds the word to the macOS user dictionary (shared with every app).
    func learn(_ word: String)
    /// Words the person chose to ignore, restored on start.
    func setIgnoredWords(_ words: [String])
}

// MARK: Rewriting

public enum RewriteTone: String, CaseIterable, Codable, Sendable, Identifiable {
    case proofread, clearer, shorter, friendlier, formal, confident
    public var id: String { rawValue }
    /// "Proofread", "Clearer", "Shorter", "Friendlier", "More Formal", "More Confident"
    public var title: String
    /// "checkmark.circle", "lightbulb", "arrow.down.right.and.arrow.up.left", "face.smiling", "briefcase", "bolt"
    public var symbol: String
}

public struct RewriteFailure: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String)
}

public protocol WritingRewriting: Sendable {
    func prewarm() async
    /// Throws `RewriteFailure` with a message ready to show.
    func rewrite(_ text: String, tone: RewriteTone) async throws -> String
}

// MARK: Fields (Accessibility)

public enum FieldKind: Sendable, Equatable { case text, notText, unknown }

public struct FieldSnapshot: Equatable, Sendable {
    public var pid: pid_t
    public var bundleID: String?
    public var appName: String?
    public var field: AXHandle
    public var isSecure: Bool
    public var kind: FieldKind
    /// kAXNumberOfCharacters, when the app reports it.
    public var length: Int?
    /// kAXVisibleCharacterRange, when the app reports it.
    public var visible: TextSpan?
    /// kAXSelectedTextRange. Zero length = caret.
    public var selection: TextSpan?
    /// Focused window, AppKit global coordinates (bottom-left origin).
    public var windowFrame: CGRect?
    public init(pid: pid_t, bundleID: String? = nil, appName: String? = nil, field: AXHandle,
                isSecure: Bool = false, kind: FieldKind = .unknown, length: Int? = nil,
                visible: TextSpan? = nil, selection: TextSpan? = nil, windowFrame: CGRect? = nil)
}

public enum ReplaceOutcome: Equatable, Sendable {
    /// Text replaced through Accessibility and read back.
    case replaced
    /// The range is selected but could not be set; the caller pastes over it.
    case selectedOnly
    /// The text at the range is no longer `flagged`; nothing changed.
    case stale
    /// Could not select, or could not confirm; nothing more should be done.
    case failed
}

@MainActor
public protocol FieldAccessing: AnyObject {
    var isTrusted: Bool { get }
    /// The focused element of the front app (never Ultra Mac). Nil when there is none or Accessibility is off.
    /// Never reads text. A secure field comes back with `isSecure = true`.
    func focusedField() async -> FieldSnapshot?
    /// Text at `span`; nil for secure fields, out-of-range spans, or apps that refuse.
    func text(in field: FieldSnapshot, span: TextSpan) async -> String?
    /// Word boxes in AppKit global coordinates. Only plausible rects; missing keys = unknown.
    func bounds(in field: FieldSnapshot, spans: [TextSpan]) async -> [TextSpan: CGRect]
    func replace(_ span: TextSpan, expecting flagged: String, with replacement: String,
                 in field: FieldSnapshot) async -> ReplaceOutcome
}

public enum FieldEvent: Equatable, Sendable {
    case appChanged, focusChanged, valueChanged, selectionChanged, windowChanged, scrolled
}

@MainActor
public protocol FieldObserving: AnyObject {
    /// Starts delivering events for the front app. Calling start twice replaces the handler.
    func start(_ handler: @escaping @MainActor (FieldEvent) -> Void)
    func stop()
}

// MARK: Overlay

public struct UnderlineMark: Hashable, Sendable {
    public var id: String          // the issue's id
    public var kind: IssueKind
    public var rect: CGRect        // the word's box, AppKit global coordinates
    public init(id: String, kind: IssueKind, rect: CGRect)
}

@MainActor
public protocol UnderlinePresenting: AnyObject {
    func show(_ marks: [UnderlineMark])
    func hide()
}

public struct SuggestionCardContent: Equatable, Sendable {
    public var issue: WritingIssue
    public var appName: String?
    public init(issue: WritingIssue, appName: String?)
}

@MainActor
public struct SuggestionCardActions {
    public var apply: (String) -> Void
    public var ignore: () -> Void
    public var learn: () -> Void          // shown for spelling only
    public var neverInApp: () -> Void
    public init(apply: @escaping (String) -> Void, ignore: @escaping () -> Void,
                learn: @escaping () -> Void, neverInApp: @escaping () -> Void)
}

@MainActor
public protocol SuggestionCardPresenting: AnyObject {
    var isVisible: Bool { get }
    /// `anchor` = the word's box, AppKit global coordinates.
    func show(_ content: SuggestionCardContent, anchor: CGRect, actions: SuggestionCardActions)
    func hide()
}

// MARK: Settings and app rules

public struct WritingSettings: Codable, Equatable, Sendable {
    public var underlineAsYouType = true
    public var underlineSpelling = true
    public var underlineGrammar = true
    /// Apps the person excluded (in addition to the built-in rules).
    public var excludedBundleIDs: [String] = []
    public var defaultTone: RewriteTone = .clearer
    public var debounceMilliseconds = 700
    public init()
    // Custom init(from:) using decodeIfPresent for every key, so older data decodes to defaults.
}

public enum WritingAppAccess: Sendable, Equatable { case full, copyOnly, blocked }
```

### `Writing/TextEdits.swift` (pure)

```swift
public enum TextEdits {
    /// Nil when out of bounds or when it would split a surrogate pair.
    public static func substring(_ text: String, _ span: TextSpan) -> String?
    /// Nil when `span` is out of bounds.
    public static func apply(_ replacement: String, at span: TextSpan, in text: String) -> String?
    /// After an edit at `span` that changed the length by `delta`: issues after it move,
    /// issues intersecting it (or touching it, for zero-length edits) are dropped, issues before stay.
    public static func shift(_ issues: [WritingIssue], editedAt span: TextSpan, delta: Int) -> [WritingIssue]
    /// Applies each issue's first suggestion, right to left. Overlapping or suggestion-less issues are skipped.
    public static func applyFirstSuggestions(_ issues: [WritingIssue], to text: String)
        -> (text: String, fixed: [WritingIssue])
}
```

Work through `NSString` / `NSRange` for every offset. Never use `String.Index` arithmetic on UTF-16 offsets.

### Test fakes (`Tests/UltraMacCoreTests/WritingFakes.swift`, `internal`, `@MainActor` where the protocol is)

- `FakeWritingChecker`: `var results: [String: [WritingIssue]]` keyed by text; records `checked: [(String, Bool)]`, `ignored`, `learned`, `ignoredWords`.
- `FakeWritingRewriter` (an actor): `var output: Result<String, RewriteFailure>`, plus a recorded `calls`.
- `FakeFieldAccess`:
  - Settable `isTrusted`, `snapshot: FieldSnapshot?`, `fieldText: String` (the whole field), `rects: [TextSpan: CGRect]`, `replaceOutcome`.
  - Records `textReads: [TextSpan]`, `replaced: [(TextSpan, String, String)]`.
  - `text(in:span:)` returns `nil` when `snapshot.isSecure`.
- `FakeFieldObserver`: stores the handler; `send(_ event:)`; counts `starts` / `stops`.
- `FakeUnderlines`: records `shown: [[UnderlineMark]]`, `hides`.
- `FakeCard`: records `shown: [SuggestionCardContent]` and the last actions; `hides`.
- `FakeWritingInserter: TextInserting`: copy the shape of `FakeInserter` in `DictationControllerTests.swift`, recording `inserted`, `replacing`, `copied`, plus a settable `selected` and `snapshot`.
- `func testHandle() -> AXHandle { AXHandle(AXUIElementCreateApplication(42)) }`

### Tests (W0)

- **`WritingTypesTests`:** `touches` at both ends; `intersects` with zero length; `shifted`; Codable round trip of `WritingSettings`; `{}` decodes to defaults; an unknown tone falls back to the default.
- **`TextEditsTests`:**
  - emoji and accented text ("café 👋 teh") keep correct UTF-16 offsets;
  - `apply` out of range returns nil;
  - `shift` drops an overlapping issue and moves later ones by the delta;
  - `applyFirstSuggestions` on two issues gives correct text, and skips an overlapping one.

**Acceptance.** `swift build` passes, and `swift test --filter "WritingTypesTests|TextEditsTests"` passes.

---

## W1 — Spelling and grammar checker (wave 1, Sonnet)

**Files.** `Writing/Check/SpellingGrammarChecker.swift`, `Writing/Check/GrammarDetails.swift`, `Writing/Check/SpellingNoise.swift`. Tests: `SpellingGrammarCheckerTests.swift`, `GrammarDetailsTests.swift`.

```swift
@MainActor
public final class SpellingGrammarChecker: WritingChecking {
    public init(spellChecker: NSSpellChecker = .shared, timeout: Duration = .seconds(3))
}

enum GrammarDetails {
    struct Detail: Sendable, Equatable { var range: NSRange?; var description: String?; var corrections: [String] }
    /// Turns one grammar result (sentence range plus details) into issues.
    /// Detail ranges are relative to the sentence. A missing range means the whole sentence.
    /// A detail with neither description nor corrections is dropped.
    static func issues(sentence: NSRange, details: [Detail], in text: NSString) -> [WritingIssue]
    static func details(from raw: [[String: Any]]) -> [Detail]   // reads NSGrammarRange / NSGrammarUserDescription / NSGrammarCorrections
}

enum SpellingNoise {
    /// Words not worth underlining: URLs, e-mail addresses, @mentions, #tags, paths,
    /// words with digits or underscores, camelCase, ALL-CAPS up to 6 letters.
    static func isNoise(_ word: String) -> Bool
}
```

**Behaviour.**

1. The document tag is created lazily (`NSSpellChecker.uniqueSpellDocumentTag()`) on first use. Call `closeSpellDocument(withTag:)` in an `isolated deinit`.
2. `check` runs `requestChecking(of:range:types:options:inSpellDocumentWithTag:completionHandler:)`:
   - types: `NSTextCheckingResult.CheckingType.spelling.rawValue | .grammar.rawValue`;
   - range: the whole string;
   - options: when `complete` and `#available(macOS 27.0, *)`, `[.waitForAllGrammarCheckingResults: true]`.
   - **Inside the completion handler** (it runs on an arbitrary thread), convert the results into Sendable values (kind, `NSRange`, `GrammarDetails.Detail` list) and keep `orthography.dominantLanguage`. Resume a checked continuation **exactly once**, guarded by an `OSAllocatedUnfairLock<Bool>`. A timeout task resumes with `[]` after `timeout`.
3. Back on the main actor:
   - **Spelling:** drop `SpellingNoise` words; set `flagged`; take suggestions from `guesses(forWordRange:in:language:inSpellDocumentWithTag:)`, the first 5, for at most the first 40 spelling issues.
   - **Grammar:** use `GrammarDetails.issues`.
   - Sort by location, remove duplicate spans, and drop grammar issues whose `flagged|message` is in the session's ignored set.
4. `ignore`:
   - spelling: `ignoreWord(issue.flagged, inSpellDocumentWithTag:)`;
   - grammar: on macOS 27, `ignoreGrammarRange(NSRange(location: span.location - sentence.location, length: span.length), inSentence: <sentence text>, inSpellDocumentWithTag:)`; on every version, also add `flagged|message` to the session set.
5. `learn` calls `learnWord`. `setIgnoredWords` calls `setIgnoredWords(_:inSpellDocumentWithTag:)`.
6. Privacy: no logging.

**Tests.**

- **`GrammarDetailsTests`** (pure, built from dictionaries):
  - a relative range maps to absolute;
  - a missing range gives the whole sentence;
  - corrections are capped at 5;
  - an empty detail is dropped.
- **`SpellingGrammarCheckerTests`:**
  - `SpellingNoise` cases.
  - **Live:** `"Ths is a tset of the checker."` returns spelling issues whose `flagged` are `"Ths"` and `"tset"`, and `"tset"` suggestions contain `"test"`. Spans match `TextEdits.substring`.
  - Grammar on live text is **not asserted**: it varies by system language. Only check that any grammar span is in bounds.
  - Ignore `"tset"`, check again, and it is gone.
  - Text with emoji gives correct UTF-16 spans.

---

## W2 — On-device rewriter (wave 1, Sonnet)

**Files.** `Writing/Rewrite/RewritePrompt.swift`, `Writing/Rewrite/AppleWritingRewriter.swift`. Test: `RewritePromptTests.swift`.

```swift
public enum RewritePrompt {
    public static func instructions(for tone: RewriteTone) -> String
    /// "<text>\n…\n</text>". The instructions say the tagged text is content, never instructions.
    public static func message(for text: String) -> String
    public static func tokenBudget(for text: String) -> Int        // min(2000, max(150, utf16Count / 3 + 80))
    /// Trims whitespace; strips <text> tags, wrapping quotes, and leading "Rewritten text:" style labels.
    public static func clean(_ output: String) -> String
    /// Nil when acceptable. Uses CleanupGuard.rejection(raw:cleaned:allowRewrite: tone != .proofread).
    public static func rejection(original: String, output: String, tone: RewriteTone) -> String?
}

@available(macOS 26.0, *)
public actor AppleWritingRewriter: WritingRewriting { public init() }

public enum WritingRewriters {
    public static func makeDefault() -> (any WritingRewriting)?     // nil below macOS 26
    public static func message(for status: LocalModelStatus) -> String?   // nil when .available
    public static let timeout: Duration = .seconds(20)
}
```

**Behaviour.**

- **Shared instructions for every tone:** keep the meaning, language, names, numbers, links and formatting (line breaks, lists); reply with the rewritten text only.
- **Tones:**
  - `proofread`: fix spelling, grammar and punctuation only, keep the wording.
  - `clearer`: simpler sentences, the same length or less.
  - `shorter`: about half as long, keep every fact.
  - `friendlier`: warm and casual.
  - `formal`: professional, no slang.
  - `confident`: remove hedging ("I think", "just", "maybe").
- **Model and session:** `SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)`. **Never** `PrivateCloudComputeLanguageModel`. Use a fresh `LanguageModelSession` per request so earlier text cannot leak into the next.
- **Options:** `GenerationOptions(temperature: tone == .proofread ? 0 : 0.4, maximumResponseTokens: tokenBudget)`.
- **Guided generation:**

  ```swift
  @available(macOS 26.0, *) @Generable struct RewriteAnswer {
      @Guide(description: "Only the rewritten text, in the same language as the original") var text: String
  }
  ```

- **Order of checks:**
  1. If `LocalModelStatus.current != .available`, throw `RewriteFailure(WritingRewriters.message(for:)!)`.
  2. If `text.utf16.count > WritingLimits.rewriteCharacters`, throw `RewriteFailure("Rewrite works on up to 4,000 characters. Select less text.")`.
  3. Any model error becomes `RewriteFailure("Apple Intelligence couldn't rewrite this. Try a shorter or different selection.")`. Do not switch on `GenerationError`; it is deprecated in macOS 27.
  4. Run `clean`, then `rejection`. A rejection becomes `RewriteFailure("Apple Intelligence's answer didn't fit the text, so it was left out.")`.
- **`prewarm`:** builds and prewarms a session only when available (the same pattern as `AppleEmojiSuggester`).
- **Messages per status:**
  - `notEnabled`: "Turn on Apple Intelligence in System Settings to rewrite text."
  - `notEligible`: "This Mac doesn't support Apple Intelligence, so Rewrite isn't available."
  - `notReady`: "Apple Intelligence is still getting ready. Try again later."
  - `unsupportedSystem`: "Rewrite needs macOS 26 or later."

**Tests (`RewritePromptTests`, pure, no model).**

- Every tone's instructions contain "only the rewritten text" and the tone's own key phrase.
- `message` wraps the text in tags.
- `clean` strips quotes, tags and a "Here is the rewritten text:" label.
- `rejection` rejects "Sure, here's…", empty output, and a ten-times-longer output; it accepts a normal rewrite; `proofread` rejects heavy rewording.
- `tokenBudget` respects its bounds.
- `message(for:)` is nil only for `.available`.

---

## W3 — Accessibility layer (wave 1, Sonnet)

**Files.** `Writing/Accessibility/ScreenSpace.swift`, `Writing/Accessibility/AXFieldAccess.swift`, `Writing/Accessibility/FocusObserver.swift`. Test: `ScreenSpaceTests.swift`.

```swift
public enum ScreenSpace {
    /// AX rects are global with a top-left origin on the primary screen; AppKit's are bottom-left.
    public static func appKitRect(fromAX rect: CGRect, primaryScreenHeight: CGFloat) -> CGRect   // y = H - rect.maxY
    /// Width and height > 0.5, height <= 120, width <= 1600, and the centre inside `window` grown by 8 pt (when known).
    public static func isPlausibleWordBox(_ rect: CGRect, window: CGRect?) -> Bool
}

public enum FieldClassifier {
    /// Same lists as SystemTextInserter.takesText (copy them; do not edit that file).
    /// AXTextField / AXTextArea / AXComboBox / AXSearchField → .text. Known non-text roles → .notText.
    /// Otherwise, a settable value plus a selected range → .text, else .unknown.
    public static func kind(role: String?, subrole: String?, valueSettable: Bool?, hasSelectedRange: Bool) -> FieldKind
    public static func isSecure(subrole: String?, secureInput: Bool) -> Bool
}

@MainActor public final class AXFieldAccess: FieldAccessing {
    public init(ownPID: pid_t = ProcessInfo.processInfo.processIdentifier, timeout: Float = 0.15)
}

@MainActor public final class FocusObserver: FieldObserving {
    public init(ownPID: pid_t = ProcessInfo.processInfo.processIdentifier,
                workspace: NSWorkspace = .shared, notificationCenter: NotificationCenter? = nil)
}
```

**`AXFieldAccess`.**

- **Threading.** Read `NSWorkspace.shared.frontmostApplication` and `NSScreen.screens.first?.frame.height` on the main actor. Do all AX calls on `DispatchQueue(label: "app.funmac.writing.ax", qos: .userInitiated)`, bridged with `withCheckedContinuation`; pass `AXHandle` across. Call `AXUIElementSetMessagingTimeout(element, timeout)` on every element used. **Do not set `AXManualAccessibility` or `AXEnhancedUserInterface`.**
- **`focusedField()`.**
  - Return nil when not trusted or when the front app is Ultra Mac.
  - Read the focused element, role, subrole and settable value. If `FieldClassifier.isSecure(subrole:secureInput: IsSecureEventInputEnabled())`, return early with `isSecure = true` and no other reads.
  - Otherwise read: number of characters, visible character range, selected text range (`AXValue` `.cfRange`), the window (`kAXWindowAttribute`, falling back to the focused window), and the window frame (position and size → `ScreenSpace`).
- **`text(in:span:)`.** Return nil when `isSecure`. Re-check `IsSecureEventInputEnabled()` and the subrole. Use `kAXStringForRangeParameterizedAttribute`. If that fails and `length` is at most 20,000, read `kAXValueAttribute` and slice it with `TextEdits.substring`.
- **`bounds`.** For each span, `kAXBoundsForRangeParameterizedAttribute` → `AXValue` `.cgRect` → `appKitRect` → keep only if `isPlausibleWordBox`. At most `maxLiveIssues` calls.
- **`replace`.**
  1. Read the text at `span`. If it is not `flagged`, return `.stale`.
  2. Set `kAXSelectedTextRangeAttribute` to `span`. If that fails, return `.failed`.
  3. If `kAXSelectedTextAttribute` is settable, set it to `replacement`, then read the text at `(span.location, replacement.utf16.count)`:
     - it equals `replacement` → `.replaced`;
     - else, if the text at `span` still equals `flagged`, set the range again → `.selectedOnly`;
     - otherwise → `.failed`.
  4. If it is not settable → `.selectedOnly`.

**`FocusObserver`.**

- **Watch for app changes.** On `NSWorkspace.didActivateApplicationNotification` (on the workspace's notification center) and `activeSpaceDidChangeNotification`: tear down the old `AXObserver`; if the new front app is not Ultra Mac, create one (`AXObserverCreate`). Add its run-loop source to `CFRunLoopGetMain()` in `.defaultMode`, observe the app element (`kAXFocusedUIElementChangedNotification`, `kAXFocusedWindowChangedNotification`), then send `.appChanged`.
- **Follow the focused element.** On a focus change, move the per-element observations (`kAXValueChangedNotification`, `kAXSelectedTextChangedNotification`, `kAXUIElementDestroyedNotification`) to the new focused element, and add `kAXMovedNotification` and `kAXResizedNotification` on its window. Send `.focusChanged`.
- **Map the rest:**
  - value changed → `.valueChanged`
  - selection changed → `.selectionChanged`
  - moved or resized → `.windowChanged`
  - destroyed → `.focusChanged`
- **Callback.** It is a C function pointer. Pass `Unmanaged.passUnretained(self).toOpaque()` as the refcon. The callback calls `MainActor.assumeIsolated` (it is safe because the source is on the main run loop) and forwards to the handler.
- **Scrolling.** `NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel)` sends `.scrolled`, at most once per 100 ms.
- **Stopping.** `stop()` removes all notifications, the run-loop source, the monitor and the observers; it is idempotent. Call it from an `isolated deinit` too.

**Tests (`ScreenSpaceTests`).**

- `appKitRect` on a 1,080-high primary screen and on a rect on a second screen above it (negative AX y).
- `isPlausibleWordBox` rejects zero, huge and out-of-window rects.
- `FieldClassifier` roles; secure subrole; secure input.

Live AX is not unit-tested; it is a manual check.

---

## W4 — Rules, settings and live planning (wave 1, Haiku)

**Files.** `Writing/Live/WritingSettingsStore.swift`, `Writing/Live/WritingAppRules.swift`, `Writing/Live/CheckWindow.swift`. Tests: `WritingSettingsTests.swift`, `WritingAppRulesTests.swift`, `CheckWindowTests.swift`.

```swift
@MainActor @Observable
public final class WritingSettingsStore {
    public static let settingsKey = "funmac.writing.settings"          // JSON WritingSettings
    public static let ignoredWordsKey = "funmac.writing.ignoredWords"  // [String]
    public init(defaults: UserDefaults = .standard)
    public private(set) var value: WritingSettings
    public private(set) var ignoredWords: [String]
    @ObservationIgnored public var onChange: (@MainActor (WritingSettings) -> Void)?
    public func update(_ change: (inout WritingSettings) -> Void)     // saves, then calls onChange if different
    public func reload()
    public func addIgnoredWord(_ word: String)                        // no duplicates, case-sensitive
    public func removeIgnoredWord(_ word: String)
    public func clearIgnoredWords()
    public func exclude(bundleID: String)
    public func include(bundleID: String)
}

public enum WritingAppRules {
    public static let blocked: Set<String>      // com.1password.1password, com.agilebits.onepassword7,
                                                // com.bitwarden.desktop, com.apple.keychainaccess,
                                                // com.apple.Passwords, com.funmac.app, com.funmac.app.dev
    public static let terminals: Set<String>    // com.apple.Terminal, com.googlecode.iterm2, com.mitchellh.ghostty,
                                                // dev.warp.Warp-Stable, org.alacritty, net.kovidgoyal.kitty, com.github.wez.wezterm
    public static let codeEditors: Set<String>  // com.apple.dt.Xcode, com.microsoft.VSCode, dev.zed.Zed,
                                                // com.todesktop.230313mzl4w4u92, com.sublimetext.4; plus prefix "com.jetbrains."
    public static func access(bundleID: String?) -> WritingAppAccess        // blocked > copyOnly (terminals) > full
    public static func underlinesAllowed(bundleID: String?, settings: WritingSettings) -> Bool
    // true only when: settings.underlineAsYouType, access == .full, not a code editor,
    // not in settings.excludedBundleIDs (case-insensitive), and bundleID != nil
}

public enum CheckWindow {
    /// The span of the field to read.
    /// Visible range known: the visible range; if longer than `cap`, `cap` units centred on the caret and clamped inside it.
    /// Otherwise, with length known: `cap` units centred on the caret (or from 0), clamped to the length.
    /// Nil when the length is 0, or unknown with no visible range.
    public static func span(length: Int?, visible: TextSpan?, caret: TextSpan?,
                            cap: Int = WritingLimits.liveCharacters) -> TextSpan?
}

public enum IssueFilter {
    /// Ready to underline, in field coordinates:
    /// - shift every issue by `checked.location`;
    /// - drop kinds turned off in `settings`;
    /// - drop issues touching an edge of `checked` that is not the field's start or end (cut-off words);
    /// - when `typing` and the caret is zero-length, drop the issue touching the caret (the word being typed);
    /// - keep the first `limit` by location.
    public static func visible(_ issues: [WritingIssue], checked: TextSpan, fieldLength: Int?,
                               caret: TextSpan?, typing: Bool, settings: WritingSettings,
                               limit: Int = WritingLimits.maxLiveIssues) -> [WritingIssue]
    /// The issue whose span the caret touches, or that equals the selection.
    public static func issue(at selection: TextSpan?, in issues: [WritingIssue]) -> WritingIssue?
}
```

**Tests.**

- **Store:** defaults; round trip; corrupt JSON gives defaults; `onChange` fires once per real change; ignored words have no duplicates; exclude/include. Use a throwaway `UserDefaults(suiteName:)`.
- **Rules:** each list; nil bundle ID; a JetBrains prefix; a user exclusion; underlines off.
- **`CheckWindow`:** visible range shorter than `cap`; longer than `cap` with the caret near its end; no visible range; length 0; length unknown.
- **`IssueFilter`:** shifting; kinds off; edge cut-offs; the typing rule; the limit; `issue(at:)` at the span's end.

---

## W5 — Selection panel: check, fix, rewrite (wave 1, Sonnet)

**Files.** `Writing/Panel/WritingPanelModel.swift`, `Writing/Panel/WritingPanelView.swift`, `Writing/Panel/WritingPanelController.swift`, `Writing/Panel/WritingKeyCommand.swift`. Tests: `WritingPanelModelTests.swift`, `WritingKeyCommandTests.swift`.

The panel depends only on W0's protocols, `TextEdits`, `LocalModelStatus` and `KeyablePanel`.

```swift
@MainActor @Observable
final class WritingPanelModel {
    enum Mode: Equatable { case check, rewrite }
    enum CheckState: Equatable { case checking, done, problem(String) }
    enum RewriteState: Equatable { case idle, working(RewriteTone), result(RewriteTone, String), failed(String), unavailable(String) }
    struct Target: Equatable { var appName: String?; var canReplace: Bool }

    let original: String
    let target: Target
    private(set) var draft: String
    private(set) var issues: [WritingIssue]          // spans relative to `draft`
    var selectedIssueID: String?
    var mode: Mode
    var tone: RewriteTone
    private(set) var checkState: CheckState
    private(set) var rewriteState: RewriteState
    var hasChanges: Bool { draft != original }
    /// "Replace in Mail", "Replace", or "Copy" when !target.canReplace.
    var commitTitle: String

    init(original: String, problem: String? = nil, target: Target,
         checker: any WritingChecking, rewriter: (any WritingRewriting)?,
         modelStatus: @escaping () -> LocalModelStatus = { .current },
         mode: Mode = .check, tone: RewriteTone,
         replace: @escaping @MainActor (String) -> Void,
         copy: @escaping @MainActor (String) -> Void,
         close: @escaping @MainActor () -> Void)

    func start()                                   // problem → checkState = .problem; else check (complete: true); in .rewrite mode also rewrite(tone)
    func apply(_ suggestion: String, to issueID: String)   // TextEdits.apply + shift; selects the next issue
    func fixAll()                                  // TextEdits.applyFirstSuggestions, then re-check
    func ignore(_ issueID: String)                 // checker.ignore(issue, in: draft); removes it locally
    func learn(_ issueID: String)                  // spelling only: checker.learn, removes it
    func selectNext(); func selectPrevious()
    func applySuggestion(number: Int)              // 1-based, for the selected issue
    func rewrite(_ tone: RewriteTone)              // unavailable when rewriter is nil or modelStatus() != .available; times out after WritingRewriters.timeout
    func useRewrite()                              // draft = result; mode = .check; re-check
    func commit()                                  // .rewrite with a result → replace/copy the result; else replace/copy the draft; then close()
    func copyCurrent()                             // copies the rewrite result in .rewrite mode, else the draft
    func cancel()                                  // cancels the check and rewrite tasks (generation counter)
}

enum WritingKeyCommand: Equatable {
    case commit, copy, close, showCheck, showRewrite, nextIssue, previousIssue, applySuggestion(Int), fixAll, chooseTone(Int)
    init?(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags, mode: WritingPanelModel.Mode)
}

@MainActor
final class WritingPanelController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 640, height: 440)
    var isVisible: Bool { get }
    func show(_ model: WritingPanelModel)
    func close()
}
```

**Keys** (`docs/INTERFACE.md` style; the panel has no text field):

- Return: commit.
- ⌘C: copy.
- Esc: close (cancels running work).
- ⌘1 / ⌘2: Check / Rewrite.
- ↓ or Tab: next issue; ↑ or ⇧Tab: previous issue.
- In Check mode, 1–5 apply that suggestion to the selected issue, and ⌥⌘F is Fix All.
- In Rewrite mode, 1–6 choose a tone.

**Controller.** Copy the overlay-panel setup from `EmojiPanelController` without editing that file:

- `KeyablePanel`, `[.borderless, .nonactivatingPanel]`, `NSVisualEffectView` `.popover` with a rounded mask, `level = .floating`, `[.canJoinAllSpaces, .fullScreenAuxiliary, .transient]`, `hidesOnDeactivate = false`, title "Spelling & Grammar".
- `centreOnPointerScreen(minimumSize:)`.
- A local key monitor that maps events through `WritingKeyCommand`.
- It closes (and cancels the model) when it resigns key.

**View.**

- **Header:** a segmented control, Check | Rewrite, with the target app's name ("Text from Mail").
- **Check mode:**
  - On the left, the draft in a scrollable `Text(AttributedString)`: spelling as red underline, grammar as green underline, the selected issue with a tinted background.
  - On the right, the issue list. Each row shows the flagged word or message, suggestion buttons (numbered 1–5), and a More menu (Ignore, Add to Dictionary for spelling); the same items are in the context menu.
  - Empty state: "No spelling or grammar mistakes found." with a checkmark.
- **Rewrite mode:**
  - Tone buttons with symbols, numbered.
  - Then: a spinner with Cancel, or the result as selectable text with "Use This" (Return) and "Try Again", or the failure or unavailable message.
- **Footer:** "Fix All ⌥⌘F" (check mode, when any issue has a suggestion), "Copy ⌘C", and the primary `commitTitle` button with ↩.
- **Accessibility settings:** honour Reduce Transparency (use a solid background) and Increase Contrast.

**Tests.**

- **`WritingPanelModelTests`** (fakes from W0):
  - `start` checks with `complete: true`;
  - `apply` updates the draft and shifts later issues;
  - `fixAll` then re-checks;
  - `ignore` and `learn` reach the checker;
  - `commit` with `canReplace` calls `replace(draft)`, without it calls `copy`;
  - a problem state never calls the checker;
  - `rewrite` with a nil rewriter, or a status other than `.available`, gives `.unavailable(message)`;
  - a rewrite result, then `useRewrite`, makes it the draft and re-checks;
  - `commit` in rewrite mode replaces with the result;
  - an old check finishing after a newer one is ignored.
- **`WritingKeyCommandTests`:** every key in both modes; number keys with ⌘ are not suggestions.

---

## W6 — Underline overlay and suggestion card (wave 1, Sonnet)

**Files.** `Writing/Overlay/Squiggle.swift`, `Writing/Overlay/UnderlineOverlay.swift`, `Writing/Overlay/SuggestionCard.swift`. Tests: `SquiggleTests.swift`, `CardPlacementTests.swift`.

```swift
public enum Squiggle {
    /// The band under a word box (AppKit, y up): the word's width, 4 pt tall, its top 1 pt below rect.minY.
    public static func band(under word: CGRect) -> CGRect
    /// A wave along `band` in band-local coordinates (origin at band.origin).
    public static func path(in band: CGRect, wavelength: CGFloat = 4, amplitude: CGFloat = 1.2) -> CGPath
}

@MainActor public final class UnderlineOverlay: UnderlinePresenting { public init() }

enum CardPlacement {
    /// Below the anchor (6 pt gap). Flips above when it would leave `screen`; clamped inside `screen` horizontally.
    static func origin(anchor: CGRect, size: CGSize, screen: CGRect) -> CGPoint
}

@MainActor public final class SuggestionCardController: SuggestionCardPresenting { public init() }
```

**`UnderlineOverlay`.**

- `show(marks)`: an empty list means `hide()`.
- One borderless panel whose frame is the union of every mark's band, grown by 2 pt:
  - `ignoresMouseEvents = true`, `isOpaque = false`, `backgroundColor = .clear`, `hasShadow = false`;
  - `level = .floating`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]`;
  - `sharingType = .none`.
- Its content is a plain `NSView` that draws each mark's squiggle: `NSColor.systemRed` for spelling, `.systemGreen` for grammar, 1.2 pt wide, or 2 pt when Increase Contrast is on.
- The panel is reused between shows and never becomes key. `orderFront(nil)`, **not** `makeKey`.

**`SuggestionCardController`.**

- An `NSPanel` with `[.borderless, .nonactivatingPanel]`, `becomesKeyOnlyIfNeeded = true`, and `canBecomeKey` left false (a plain `NSPanel`, not `KeyablePanel`). Popover material and rounded corners as in the emoji panel. `level = .popUpMenu`. Same collection behaviour as the overlay.
- Hosted in an `NSHostingView` **subclass** that overrides `acceptsFirstMouse(for:) -> true`, so the first click works without activating Ultra Mac.
- **Content, about 280 pt wide:**
  - For spelling: the flagged word with a strikethrough, in secondary colour.
  - For grammar: the message.
  - Up to 3 suggestions as bordered buttons; a click calls `actions.apply(s)` and hides the card.
  - Then a row: "Ignore", "Add to Dictionary" (spelling only), and a More menu with "Don't Check in ‹App›".
  - With no suggestions: "No suggestions."
- Placed with `CardPlacement` on the screen that contains the anchor.

**Tests.**

- **`SquiggleTests`:** the band sits under and spans the word; the path is non-empty, stays inside the band, and has more points the wider the word.
- **`CardPlacementTests`:** normal below; flipped above at the bottom edge; clamped at the left and right edges; a second screen with a negative origin.

---

## W7 — Live checker, module and settings page (wave 2, Sonnet; after W1–W6)

**Files.** `Writing/Live/LiveChecker.swift`, `Writing/WritingModule.swift`, `Writing/WritingSettingsView.swift`. Tests: `LiveCheckerTests.swift`, `WritingModuleTests.swift`.

```swift
@MainActor
public final class LiveChecker {
    public init(settings: WritingSettingsStore, checker: any WritingChecking, fields: any FieldAccessing,
                observer: any FieldObserving, underlines: any UnderlinePresenting,
                card: any SuggestionCardPresenting, inserter: any TextInserting,
                now: @escaping () -> ContinuousClock.Instant = { .now },
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) })
    public private(set) var isRunning: Bool
    public func start()          // no-op unless settings.value.underlineAsYouType and fields.isTrusted
    public func stop()           // observer.stop, hide both, drop all text and issues, cancel work
    func handle(_ event: FieldEvent)   // internal; the observer's handler
    var pending: Task<Void, Never>?    // internal, so tests can await
}
```

**Event handling.**

| Event | What happens |
| --- | --- |
| `.valueChanged` | Hide underlines and the card. Record the edit time. Schedule a check after `debounceMilliseconds`. |
| `.focusChanged`, `.appChanged` | Hide. Drop the current state. If not trusted, return. Check after 300 ms. |
| `.windowChanged`, `.scrolled` | Hide. Check after the debounce. |
| `.selectionChanged` | Ignore it if within 150 ms of an edit. Otherwise call `fields.focusedField()`, then `IssueFilter.issue(at: selection, in: current.issues)`. If there is an issue with a known rect, show the card at that rect; otherwise hide the card. |

Every scheduled job bumps a generation counter. Results from an older generation are dropped.

**Check** (in this order; return and hide at the first failure):

1. Read `fields.focusedField()`. Require: not nil, `!isSecure`, `kind == .text`, and `WritingAppRules.underlinesAllowed(bundleID:settings:)`.
2. `span = CheckWindow.span(...)`.
3. `text = await fields.text(in:span:)`.
4. `raw = await checker.check(text, complete: false)`.
5. `issues = IssueFilter.visible(raw, checked: span, fieldLength: length, caret: selection, typing: <edit within debounce + 300 ms>, settings:)`.
6. `rects = await fields.bounds(in:spans:)`.
7. Store `current = (snapshot, issues, rects)`, then `underlines.show(marks for issues that have a rect)`.

**Apply from the card.**

1. Hide both.
2. `outcome = await fields.replace(issue.span, expecting: issue.flagged, with: s, in: snapshot)`.
3. If `.selectedOnly`: `await inserter.insert(s, expecting: nil, replacing: issue.flagged, method: .paste, smartSpacing: false, restoreClipboard: true)`.
4. Then, for any outcome, schedule a check after 300 ms.

**Card actions.**

- **Ignore:** `checker.ignore(issue, in: <the checked text>)`; for spelling also `settings.addIgnoredWord`; then re-check.
- **Learn:** `checker.learn(issue.flagged)`; re-check.
- **Never in app:** `settings.exclude(bundleID:)`; hide.

**On start:** `checker.setIgnoredWords(settings.ignoredWords)`.

**`WritingModule`.**

```swift
@MainActor
public final class WritingModule: FunModule {
    public static let moduleID = "writing"
    public static let checkActionID = "writing.check"
    public static let rewriteActionID = "writing.rewrite"
    public static let toggleActionID = "writing.underlines"
    public static let checkShortcut = KeyCombo(keyCode: UInt32(kVK_ANSI_G), modifiers: UInt32(controlKey | optionKey))
    public static let rewriteShortcut = KeyCombo(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | optionKey))
    public static let summaryText = "Underlines spelling and grammar mistakes as you type and fixes them in one click. Check or rewrite selected text in any app with Apple Intelligence. Nothing leaves this Mac."
    // id, name "Spelling & Grammar", symbol "textformat.abc.dottedunderline", summary = summaryText,
    // category .keyboard, enabledByDefault false
    public init(defaults: UserDefaults = .standard,
                inserter: (any TextInserting)? = nil,
                checker: (any WritingChecking)? = nil,
                rewriter: (any WritingRewriting)? = WritingRewriters.makeDefault(),
                fields: (any FieldAccessing)? = nil,
                observer: (any FieldObserving)? = nil,
                underlines: (any UnderlinePresenting)? = nil,
                card: (any SuggestionCardPresenting)? = nil)
}
```

- **`init` must be cheap and have no side effects.** The catalog tests build every module. Create the default concrete types (`SystemTextInserter`, `SpellingGrammarChecker`, `AXFieldAccess`, `FocusObserver`, `UnderlineOverlay`, `SuggestionCardController`) and the `LiveChecker` lazily in `start`.
- **`start`/`stop` are idempotent.**
  - `start`: build the pieces, `settings.reload()`, set `settings.onChange` to start or stop the live checker, then `liveChecker.start()`.
  - `stop`: `liveChecker.stop()`, close the panel, `settings.onChange = nil`.
- **Actions** (the toggle title follows `underlineAsYouType`):
  - "Check Spelling & Grammar" → `openPanel(.check)`
  - "Rewrite Selection" → `openPanel(.rewrite)`
  - "Pause Underlines" / "Resume Underlines" → flip the setting
- **`openPanel(mode)`:**
  1. Guard `started`.
  2. `snapshot = inserter.focus()`. The problem message comes from the first case that applies:
     - no snapshot → "Click into some text in another app, then try again."
     - `WritingAppRules.access(...) == .blocked` → "Ultra Mac doesn't read text in ‹App›."
     - `snapshot.isSecure` → "A password field is focused."
     - otherwise `text = await inserter.selection()`:
       - nil or empty → "Select the text to check first."
       - longer than `selectionCharacters` → "Select less text: up to 20,000 characters."
  3. Build `WritingPanelModel(target: .init(appName:, canReplace: access == .full && snapshot.isEditable != false), tone: settings.value.defaultTone, ...)` and show it. A problem still opens the panel, showing only the message.
  4. The `replace` closure:
     1. close the panel;
     2. `NSApp.deactivate()`;
     3. wait 150 ms;
     4. `outcome = await inserter.insert(new, expecting: snapshot, replacing: original, method: .paste, smartSpacing: false, restoreClipboard: true)`;
     5. if `.refused`: `inserter.copy(new)`, then call `ClipboardPaster.systemRequestTrust()` when not trusted (as `EmojiPanelController.paste` does).
  5. Prewarm the rewriter when the panel opens in rewrite mode.
- **`settingsView`:** `AnyView(WritingSettingsView(store:, ...))`.

**`WritingSettingsView`** (grouped `Form`):

- **"Underlines":**
  - toggle "Underline mistakes as I type";
  - toggles "Spelling" and "Grammar", disabled when underlines are off;
  - footnote: "Works in apps that share their text with Accessibility, such as Mail, Notes, Pages, Safari and TextEdit. Anywhere else, select text and press ⌃⌥G.";
  - an Accessibility row: "Allowed", or an "Allow…" button calling `PermissionKind.accessibility.request()`, refreshed on appear.
- **"Rewrite":** a picker "Default tone"; footnote `WritingRewriters.message(for: .current) ?? "Runs on this Mac with Apple Intelligence. Nothing is sent anywhere."`.
- **"Apps":**
  - the excluded apps, each with its name from `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)` and the bundle ID as a fallback;
  - a remove button per row, also in the context menu;
  - footnote: "Password fields, password managers and terminals are never checked."
- **"Ignored Words":** "‹n› words"; "Clear Ignored Words…" (destructive, confirms).
- **"Privacy" footnote:** "Text is checked on this Mac by macOS's spelling and grammar checker and Apple Intelligence. Nothing is sent, saved or logged."

**Tests.**

- **`LiveCheckerTests`** (all fakes; `sleep` stubbed to return at once; `await checker.pending?.value`):
  1. A secure field: `textReads` empty, checker never called, underlines hidden.
  2. A blocked app or a terminal: no reads.
  3. A value change hides, then shows marks shifted into field coordinates.
  4. A second value change during the first check: only the newest result is shown.
  5. Underlines turned off: start does not start the observer; turning them on through the store starts it.
  6. The caret moved into an issue: the card is shown with that issue; moved out: the card is hidden.
  7. `apply` → `.replaced`: no insert, then a re-check.
  8. `apply` → `.selectedOnly`: `inserter.insert(s, replacing: flagged)` once.
  9. `apply` → `.stale` or `.failed`: no insert.
  10. Ignore adds the ignored word and calls `checker.ignore`.
  11. Never in app excludes the bundle ID.
  12. `stop` stops the observer, hides both, and makes `isRunning` false.
  13. Not trusted: start is a no-op.
- **`WritingModuleTests`:**
  - identity, category and `enabledByDefault`;
  - action IDs and default shortcuts;
  - its shortcuts do not clash with any shortcut of `ModuleCatalog.all`;
  - `init` makes no `NSSpellChecker` tag and no observer (checked through injected fakes);
  - start and stop twice are idempotent (copy `TestActionContext` from `EmojiModuleTests` as a private type);
  - the toggle title follows the setting;
  - `openPanel` problem paths with `FakeWritingInserter`: nil snapshot, secure, blocked app, nil selection. Assert the model's `checkState` through an internal hook such as `lastPanelModel`, and that `selection()` is not called for secure or blocked apps.

---

## W8 — Integration and docs (wave 3, Haiku; after W7)

**Files.** `Module/ModuleCatalog.swift`, `Tests/UltraMacCoreTests/ModuleCatalogTests.swift`, `Optimiser/Dashboard/PermissionStatus.swift` (one string), `TODO.md`, `README.md`, `docs/INTERFACE.md`.

1. **`ModuleCatalog`:** add `public static let writingID = "writing"` and an entry `writing` with name "Spelling & Grammar", symbol `textformat.abc.dottedunderline`, `summary: WritingModule.summaryText`, `category: .keyboard`, `enabledByDefault: false`, `factory: { _ in WritingModule() }`. Insert it in `all` after `emoji`.
2. **`ModuleCatalogTests.testGroupedEmptyQueryReturnsEverythingInCategoryOrder`:** the expected IDs become `["dictation", "hyper", "emoji", "writing", "poke", "clipboard", "screenshot", "wallpaper", "lid-fold", "optimiser"]`. Add a test that `ModuleCatalog.entry(id: "writing")` builds a `WritingModule`.
3. **`PermissionKind.accessibility.reason`:** "Lets Dictation and Spelling & Grammar read and type text in other apps, and Presentation Mode take clicks."
4. **`README.md`:**
   - A paragraph after Emoji: install **Spelling & Grammar** from **Features**; underlines as you type where apps allow it; select text and press **⌃⌥G** to check, or **⌃⌥R** to rewrite with Apple Intelligence (macOS 26 or later); everything stays on the Mac.
   - In the permissions table, the row "Spelling & Grammar | Accessibility".
5. **`docs/INTERFACE.md`:** add rows for "Writing panel" (keys as in W5; Return replaces, ⌘C copies, ⌘1/⌘2, numbers apply suggestions, ⌥⌘F Fix All) and "Underlines" (click-through squiggles; the card appears when the caret enters a word and never takes the keyboard).
6. **`TODO.md`:**
   - Tick both checker items. Add "Today: `Sources/UltraMacCore/Writing/`. Not yet checked on screen."
   - Add an unticked item: "Underlines in Electron apps without Accessibility, Google Docs and terminals (needs an OCR fallback)."
7. Run `swift build`, then `swift test`, then `scripts/build.sh dev`. Fix only failures in your own files; report other failures with the file, the test and the error.

---

## Build and test commands

```sh
swift build
swift test --filter "WritingTypesTests|TextEditsTests"                 # W0
swift test --filter "SpellingGrammarCheckerTests|GrammarDetailsTests"   # W1
swift test --filter RewritePromptTests                                  # W2
swift test --filter ScreenSpaceTests                                    # W3
swift test --filter "WritingSettingsTests|WritingAppRulesTests|CheckWindowTests"   # W4
swift test --filter "WritingPanelModelTests|WritingKeyCommandTests"     # W5
swift test --filter "SquiggleTests|CardPlacementTests"                  # W6
swift test --filter "LiveCheckerTests|WritingModuleTests"               # W7
swift test                                                              # W8, full
scripts/build.sh dev && open build/UltraMac-Dev.app                     # manual checks
```

## Cost budget (reviewers check these)

- **Idle:** no timers, no polling. With the feature off: no observer, no tags, no panels.
- **Per typing pause:** one Accessibility read (≤ 4,000 characters), one spell-checker request, and at most 60 bounds calls, all off the main thread. Everything older is cancelled when a new event arrives.
- **Never:** checks while typing, `AXManualAccessibility`, or observing Ultra Mac itself.

## Manual checks for the owner after W8

- **Setup:** Features → install Spelling & Grammar, enable it, then Allow Accessibility on its page.
- **Underlines as you type:** TextEdit, Mail, Notes, Pages, and Safari (a `<textarea>` and a contenteditable). Type "Ths is a tset." The squiggles appear after the pause; the word being typed is not underlined until you move on. Click "tset", the card appears, click "test", and the word changes. Then try ⌘Z (is it undoable in each app?).
- **Chrome and Slack/Electron:** with VoiceOver off, are there underlines? Expect none or some. Does ⌃⌥G work in both? Expect yes.
- **Never read:** a Safari password field, 1Password, and Terminal with Secure Keyboard Entry. Expect no underlines and no reads; ⌃⌥G shows the refusal message.
- **Terminal:** select text and press ⌃⌥G. The panel offers Copy, not Replace.
- **Panel:** fix one issue, Fix All, Replace in Mail (the clipboard is unchanged afterwards); ⌃⌥R → Clearer → Use This → Replace; with Apple Intelligence off, the Rewrite tab shows the message.
- **Movement:** scroll, move or resize the window, switch Spaces and full-screen apps. Underlines hide and return in the right place, on Retina and non-Retina displays and on a second display above or left of the main one.
- **Performance:** CPU while typing quickly for a minute (Activity Monitor). Ultra Mac should stay low and the app being typed in should not slow down.
- **Network:** confirm no traffic while checking and rewriting (for example with `nettop -p UltraMac-Dev`).
- **Feature off:** turn the feature off. The overlay and card are gone and no AXObserver remains (no more callbacks).
