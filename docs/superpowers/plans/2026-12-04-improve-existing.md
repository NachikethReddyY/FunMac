# Improve what exists: implementation plan

Date: 2026-12-04. Branch: `feat/todo-improvements`. One PR.

Covers every item under "## Improve what exists" in `TODO.md` **except**
emoji and symbol search, GIF search and the spelling checker.

Each work package (P1–P7) is written so an implementer with **no other
context** can build it. Read "Rules for every package" first, then only your
package.

---

## Rules for every package

- Repo: `/Users/nr/Developer/FunMac`. Swift package, macOS 15+, Swift 6
  language mode (strict concurrency). Code lives in `Sources/UltraMacCore`;
  the app entry point is `Sources/UltraMac`. Tests use **Swift Testing**
  (`import Testing`, `@Test`, `#expect`) in `Tests/UltraMacCoreTests`.
- **Edit only the files your package owns** (listed in each package and in
  the ownership table). Packages in the same wave run at the same time in
  **one shared checkout**. If you need a change in a file you do not own,
  stop and write it under "Handoff notes" at the end of your report.
- Keep the tree compiling. Write new files whole; do not leave a
  half-edited file while you go and build something else. If `swift build`
  fails in a file you do **not** own, another package is mid-edit: wait a
  minute and retry. Do not touch that file.
- Build: `swift build`. Tests: `swift test --filter <YourSuiteName>` while
  working, then `swift test` once at the end. SwiftPM locks `.build`, so a
  build may wait for another package's build; that is normal.
- Do **not** commit, stage or unstage anything. A file
  `FunMacDEV-iOS-Default-1024@1x.png` is staged by the owner: leave it alone.
- No new package dependencies. `Package.swift` is not edited by anyone.
- UI follows `docs/INTERFACE.md` (Apple HIG on macOS): standard controls,
  system colors and text styles; title-style capitals for menus, buttons and
  headings; sentence-style for setting names; an ellipsis (…) only when more
  input is needed; destructive actions ask first and are never the default
  button; per-row commands in a More menu **and** the context menu.
- Own code and own artwork only. No images, frames or icons copied from
  other apps or from Apple's marketing resources.
- Settings keys go under `funmac.<module-id>.` in `UserDefaults` so the
  hub's "Delete its data" removes them.
- End your report with: files changed, tests added, test result, anything
  not done, handoff notes.

---

## What exists today (audit, read from source on 2026-12-04)

### Screenshots

- `ScreenshotModule` has region, full screen, window, color, scrolling and
  cut-out captures (Control-Option-Shift + 4/3/5/6/7/8) and the clothesline
  toggle. Each capture is copied, saved, hung on the clothesline and added
  to clipboard history. The editor (`CaptureEditor.swift`) only opens when
  "Open the editor after each capture" is on. **It is off by default.**
- Editor: box, highlight, arrow, blur, step, undo, Redact Sensitive Text,
  Copy Text, Pin, Save, Copy, Done.
- `ImageEncoder.encode(_:as:quality:)` writes PNG/JPEG/HEIC/TIFF.
- **No styling at all**: no backdrop, padding, frames, canvas sizes, saved
  styles, multi-image layout or export sizing.

### Screenshot OCR

- `TextRecognizer.lines(in:)` runs Vision `VNRecognizeTextRequest`
  (accurate, language correction) and works. It names files, writes
  Spotlight descriptions, finds sensitive text and backs Copy Text.
- Gaps:
  1. **Hard to reach.** Copy Text exists only in the editor toolbar, and
     the editor is off by default. No menu command, no shortcut, nothing on
     the clothesline card menu.
  2. **English only.** No `recognitionLanguages` and no
     `automaticallyDetectsLanguage`, so Vision uses its default (en-US).
  3. Lines are joined in Vision's result order, which is not guaranteed to
     be top-to-bottom reading order.
  4. No QR or barcode reading.

### Dictation pill

- `Dictation/UI/DictationHUD.swift`, private `Glass` modifier. On macOS 26
  it uses `.glassEffect(.regular)` **under two opaque fills**
  (`black 0.22` and `white 0.06`), which flatten the glass into a dark
  slab. That is why it reads as "not glassy". There is a rim stroke and a
  shadow. Reduce Transparency and Increase Contrast paths exist.

### Dictation key

- One trigger only: `DictationSettings.trigger: TriggerKey`
  (`fn`, right ⌘, right ⌥, right ⌃, none).
- `DictationKeyTap` taps **keyDown and flagsChanged only, not keyUp**, so a
  plain key such as F13 can never be a hold-to-talk trigger today.
- **Bug:** `DictationServices.isTriggerDown` checks `.maskCommand`,
  `.maskAlternate` and `.maskControl`, which are also set by the **left**
  keys. With right ⌘ as the trigger, holding left ⌘ makes the controller
  think the trigger is still down (lost-release detection and
  `waitForTriggerRelease` wait for nothing). The device-dependent bits in
  `TriggerKey.flagMask` are the right ones to use.
- `ShortcutCapture.keyName` has no names for F13–F20 (key codes 105, 107,
  113, 106, 64, 79, 80, 90), so they cannot be shown in menus.

### Clipboard manager

- 360×420 floating panel: search field, plain list (SF Symbol + 2 lines of
  text), "Image 1200×800" for images, single click **pastes at once**,
  context menu Paste/Pin/Delete, ⌘⌫ delete. No preview, no thumbnails, no
  source app or time, no type filter, no paste-as-plain-text, no quick
  number keys, no More menu (INTERFACE.md asks for one).
- `ClipboardStore.items(matching:limit:offset:)` (GRDB) already stores a
  `kind` column that is never filtered on.

### Optimiser

- FSEvents watcher per folder rule → settle gate → `RuleMatcher` →
  `ImagePipeline` (an `actor`) → JSON ledger → dashboard with totals, a
  14-day chart and recent files. No rules exist until the user adds one.
- Real bugs and weaknesses:
  1. **`FolderWatcher` uses `kFSEventStreamCreateFlagIgnoreSelf`.** Files
     written by Ultra Mac itself, i.e. **Ultra Mac's own screenshots**, are
     never reported, so pointing the optimiser at the screenshot folder
     does nothing for them.
  2. **Extended attributes are lost on replace.** `replaceItemAt` keeps
     dates, permissions and Finder comments, not other xattrs. Optimised
     screenshots lose `com.apple.metadata:kMDItemIsScreenCapture` and the
     Spotlight description Ultra Mac writes; downloads lose
     `kMDItemWhereFroms`. (Verify with the test in P5.)
  3. **Unbounded work.** Every file spawns a `Task` that is MainActor
     isolated, so settle polling and `FileFactsReader` (ImageIO header
     reads) run on the main thread. "Process existing" on a big folder
     starts thousands of tasks at once.
  4. **One file at a time on the cooperative pool.** `ImagePipeline` is an
     actor whose engines do blocking work (`PNGQuantEngine` calls
     `waitUntilExit`), which blocks a Swift concurrency thread and
     serialises everything.
  5. **Flood guard drops files for good.** Files over `maxFilesPerBurst`
     are skipped and never retried.
  6. **Nothing catches up.** Files that arrive while Ultra Mac is not
     running are never processed (the stream starts at "now").
  7. Every ledger append rewrites the whole JSON file (up to 5,000
     records).
  8. Even an old, settled file waits at least one second in the settle gate.
- Stats today: total saved, today, last 7 days, replaced/kept/failed counts,
  14-day chart, % of original size. No time spent, no per-folder view, no
  "working now" state, no skipped counts, no menu bar presence (the module
  has no actions).

### Shortcuts (App Intents) feasibility

- `scripts/build.sh` builds with `swift build` and assembles the bundle by
  hand. Shortcuts finds App Intents through `Contents/Resources/Metadata.appintents`,
  which Xcode's build system produces with `appintentsmetadataprocessor`.
  The tool is installed (`xcrun appintentsmetadataprocessor`), but it needs
  the compiler's const-value files (`--swift-const-vals-list`), which
  `swift build` does not emit without undocumented frontend flags passed
  through `unsafeFlags`. **Honest answer: not reliably possible in this
  build today.** Decision below.

---

## Decisions

- **App Intents: deferred.** Instead, P1 + P6 ship a **command-line mode**
  of the app binary that Shortcuts ("Run Shell Script"), Automator and
  Folder Actions can call:
  `"/Applications/UltraMac.app/Contents/MacOS/UltraMac" --style "<Style name>" [--output <file or folder>] [--format png|jpeg] [--width <px>] <image>…`
  It renders headless (CoreGraphics only) and exits without starting the
  app UI. A real App Intents spike can be a later, separate task (switch
  the app to an `xcodebuild` target or prove the const-values route).
- **Per-keyboard dictation keys** are done by allowing **several trigger
  keys at once**: fn/🌐 exists only on the built-in keyboard, F13–F20 only
  on the mechanical one, so each keyboard naturally uses its own key. No
  IOHID device filtering (needs Input Monitoring, much more code; defer).
  "Layers" = each trigger key can have its own action (normal dictation,
  dictation in a chosen style, or Edit Selection by Voice), and a QMK/VIA
  keyboard layer can send F13–F20.
- **Device frames** are drawn with our own CoreGraphics paths and named
  generically in the UI: "Phone", "Tablet", "Laptop". No Apple artwork.
- Clipboard rows: **single click selects, Return or double-click pastes**
  (today a single click pastes; that is easy to trigger by accident and is
  unlike other Mac lists).
- The optimiser **does not** add folders by itself (it replaces files with
  no backup, decision D3). It offers one-click "Add Screenshots Folder" in
  its empty state.

---

## Waves, packages and file ownership

| Wave | Package | Model | Owns (exclusive within its wave) |
| --- | --- | --- | --- |
| 1 | P1 Styling engine | Sonnet | new `Sources/UltraMacCore/Screenshot/Styling/` (`ShotStyle.swift`, `ShotComposer.swift`, `ShotFrames.swift`, `StyleStore.swift`, `ShotExport.swift`, `StyleCommand.swift`); new tests `ShotComposerTests.swift`, `ShotStyleTests.swift`, `StyleCommandTests.swift` |
| 1 | P2 Screenshot OCR | Haiku | `Screenshot/TextRecognizer.swift`, new `Screenshot/OCRText.swift`, `Screenshot/ScreenshotModule.swift`, `Clothesline/CardMenu.swift`, `Clothesline/ClotheslineController.swift`; new test `OCRTextTests.swift` |
| 1 | P3 Dictation keys + glass | Sonnet | `Dictation/Settings/DictationSettings.swift`, new `Dictation/Input/TriggerBinding.swift`, `Dictation/Input/DictationKeyTap.swift`, `Dictation/DictationController.swift`, `Dictation/DictationModule.swift`, `Dictation/UI/DictationPage.swift`, `Dictation/UI/DictationHUD.swift`, `Hub/ShortcutCapture.swift`; tests `DictationControllerTests.swift`, new `DictationTriggerTests.swift` |
| 1 | P4 Clipboard redesign | Sonnet | everything in `Sources/UltraMacCore/Clipboard/`; tests `Clipboard*Tests.swift` (existing and new) |
| 1 | P5 Optimiser | Sonnet | everything in `Sources/UltraMacCore/Optimiser/`; tests `OptimiserServiceTests.swift`, `SavingsSummaryTests.swift`, `ImagePipelineTests.swift`, new `OptimiserQueueTests.swift`, `XattrCopyTests.swift`, `OptimiserStatsTests.swift` |
| 2 | P6 Styling UI + wiring | Sonnet | new `Screenshot/Styling/StyleEditorView.swift`, `Screenshot/Styling/StyleEditorController.swift`; `Screenshot/ScreenshotModule.swift`, `Screenshot/CaptureEditor.swift`, `Screenshot/ScreenshotSettingsView.swift`, `Clothesline/CardMenu.swift`, `Clothesline/ClotheslineController.swift`, `Sources/UltraMac/main.swift`; may make small fixes in P1's Styling files |
| 3 | P7 Integration | Haiku | `Module/ModuleCatalog.swift`, `Tests/UltraMacCoreTests/ModuleCatalogTests.swift`, `TODO.md`, `docs/INTERFACE.md`, `README.md`; full build and test |

Shared files and who owns them:

- `ModuleCatalog.swift` (summaries): **P7 only**.
- `StatusMenu.swift`: **nobody**. New module actions appear in the menu
  bar menu automatically (it lists each enabled module's `actions`).
- Settings panes (`UI/SettingsPanes.swift`): **nobody**. Each module's
  settings live in its own `settingsView`.
- `Package.swift`, `scripts/build.sh`, `Resources/Info.plist`: **nobody**.
- `ScreenshotModule.swift`, `CardMenu.swift`, `ClotheslineController.swift`:
  P2 in wave 1, then P6 in wave 2 (never at the same time).

---

## P1 — Screenshot styling engine (wave 1, Sonnet)

**Goal.** A pure, testable renderer that turns one or more screenshots into
a styled image (backdrop, padding, corners, shadow, frame, canvas size,
multi-image layout) and exports it as PNG or JPEG at any size, plus saved
styles and a command-line entry. **No UI** (P6 builds it).

**Files (create all):** `Sources/UltraMacCore/Screenshot/Styling/`
`ShotStyle.swift`, `ShotComposer.swift`, `ShotFrames.swift`,
`StyleStore.swift`, `ShotExport.swift`, `StyleCommand.swift`.
Tests: `ShotStyleTests.swift`, `ShotComposerTests.swift`,
`StyleCommandTests.swift`.

**Types (all `public`, `Codable, Equatable, Sendable` unless noted):**

```swift
public struct RGBA: Codable, Hashable, Sendable { var r, g, b, a: Double }   // 0...1, sRGB

public enum Backdrop: Codable, Hashable, Sendable {
    case none                                   // transparent
    case solid(RGBA)
    case gradient([RGBA], angleDegrees: Double) // 2+ stops, evenly spaced
    case wallpaper                              // image passed in at render time
    case blurred                                // the (first) screenshot, scaled to fill, Gaussian blur
}

public enum ShotFrame: String, Codable, CaseIterable, Sendable {
    case none, windowLight, windowDark, browserLight, browserDark, phone, tablet, laptop
}

public enum CanvasSize: Codable, Hashable, Sendable {
    case fit                                  // content + padding
    case aspect(width: Int, height: Int)      // ratio only, e.g. 1:1, 16:9, 4:3, 9:16
    case pixels(width: Int, height: Int)      // exact output, e.g. 1600×900
    static let presets: [(title: String, size: CanvasSize)]
    // "Fit", "Square", "16:9", "4:3", "9:16 Story", "X / Twitter 1600×900",
    // "Instagram 1080×1350", "LinkedIn 1200×627", "Open Graph 1200×630"
}

public enum MultiLayout: String, Codable, CaseIterable, Sendable { case row, column, grid }

public struct ShotStyle: Codable, Hashable, Identifiable, Sendable {
    var id: UUID; var name: String
    var backdrop: Backdrop = .gradient([...two pleasant colours...], angleDegrees: 135)
    var padding: Double = 0.08        // fraction of the content's long edge, 0...0.5
    var cornerRadius: Double = 12     // points at 1x; scaled by `scale`
    var shadow: Double = 0.5          // 0 = none, 1 = strong
    var frame: ShotFrame = .none
    var browserTitle: String = ""     // text in the browser frame's address bar
    var canvas: CanvasSize = .fit
    var layout: MultiLayout = .row
    var spacing: Double = 0.04        // between images, fraction of long edge
    static let builtIns: [ShotStyle]  // "Clean" (gradient), "Plain White", "Dark Window", "Phone Mockup"
}

public struct ExportOptions: Codable, Hashable, Sendable {
    enum Format: String, Codable, CaseIterable { case png, jpeg }
    enum Size: Codable, Hashable { case original; case width(Int); case longEdge(Int); case scale(Double) }
    var format: Format = .png; var jpegQuality: Double = 0.9; var size: Size = .original
}
```

`ShotComposer` (an `enum` of `static` funcs, nonisolated, safe off the
main thread):

```swift
public static func render(_ images: [CGImage], style: ShotStyle,
                          wallpaper: CGImage? = nil, scale: CGFloat = 2) -> CGImage?
```

Behaviour:
1. Each image gets its frame (`ShotFrames.draw…`) then rounded corners
   (corners clip the screenshot, or the frame's outer shape when framed).
2. Images are laid out by `layout` with `spacing`; in `.grid`, columns =
   `ceil(sqrt(n))`. Different heights in a row are centred; widths in a
   column are centred. Do not upscale images to match each other.
3. Content box + padding gives the `.fit` canvas. For `.aspect`/`.pixels`,
   the canvas is the smallest size of that ratio (or exact pixels) that
   holds content + padding; content is **scaled down to fit** and centred,
   never cropped, never upscaled above 1:1 in `.aspect`.
4. Backdrop fills the canvas: solid; linear gradient at the angle;
   wallpaper aspect-filled (fallback to the default gradient when
   `wallpaper` is nil); blurred = first image aspect-filled, `CIGaussianBlur`
   radius ≈ 3% of the long edge, clamped to extent, slightly darkened.
5. Shadow: `CGContext.setShadow` under each framed image; offset y and blur
   proportional to the image size times `shadow`. `shadow == 0` draws none.
6. Output: 8-bit sRGB, premultiplied alpha, top-left placement maths with a
   flipped context (copy the flip helpers' approach from
   `AnnotationRenderer`). Return nil for empty input or zero-size images.

`ShotFrames` draws, with paths only (no bitmaps):
- `window*`: title bar (height ≈ 28 pt × scale) with three 12 pt circles
  (red, yellow, green, our own colours), 1 px hairline border.
- `browser*`: window title bar plus a toolbar row with back/forward
  chevrons drawn as paths and a rounded address field showing
  `browserTitle` (CoreText, system font) or blank.
- `phone`: rounded body (corner ≈ 14% of width), bezel ≈ 4% of width, a
  pill-shaped camera cutout at the top, two side buttons; the screenshot is
  aspect-filled into the screen area with the screen's corner radius.
- `tablet`: uniform bezel ≈ 5%, rounded body, small dot camera.
- `laptop`: lid with thin bezel and a top notch, plus a wider flat base
  (trapezoid) below; screenshot aspect-fits into the lid screen.
- `func contentInsets(for: ShotFrame, contentSize: CGSize, scale:) -> (outer: CGSize, screen: CGRect)`
  so the composer can size things before drawing (pure, tested).
- Edge case: a **window capture** already has its own window chrome. P6
  passes `frame: .none` for `.window` captures when the style's frame is a
  window/browser frame (document this in a doc comment; the composer itself
  just draws what it is told).

`ShotExport`:
```swift
public static func resized(_ image: CGImage, to size: ExportOptions.Size) -> CGImage   // high-quality interpolation; .original returns image
public static func data(_ image: CGImage, options: ExportOptions) -> Data?           // JPEG flattens alpha onto white
public static func fileExtension(_ options: ExportOptions) -> String
```
Reuse `ImageEncoder.encode(_:as:quality:)` from `ScreenshotFormat.swift`
(do not edit that file). Width/long edge below 16 px or above 16,384 px is
clamped.

`StyleStore` (`@MainActor public final class`, `@Observable`), defaults
injectable:
- keys `funmac.screenshot.styles` (JSON `[ShotStyle]`),
  `funmac.screenshot.autoStyleID` (String UUID or absent),
  `funmac.screenshot.exportOptions` (JSON).
- `styles` (built-ins when nothing saved), `add`, `update`, `remove`,
  `rename`, `style(named:)` (case-insensitive), `autoStyle: ShotStyle?`,
  `setAutoStyle(_ id: UUID?)`, `exportOptions`. Removing the auto style
  clears auto-apply. Undecodable data falls back to built-ins.
- Also `nonisolated static func load(defaults:) -> [ShotStyle]` for the
  command line.

`StyleCommand` (pure parsing + run):
```swift
public struct StyleCommand: Equatable { var styleName: String?; var output: String?; var format: ExportOptions.Format?; var width: Int?; var inputs: [String] }
public static func parse(_ arguments: [String]) -> Result<StyleCommand, StyleCommandError>   // arguments after the executable
public static func isStyleInvocation(_ arguments: [String]) -> Bool                       // contains "--style"
public static func run(_ arguments: [String], defaults: UserDefaults = .standard) -> Int32 // exit code
```
- `--style <name>` (missing name = the auto style, else the first built-in),
  `--output <path>` (a folder, or a file when one output is produced;
  default: next to each input as `<name> styled.<ext>`), `--format`,
  `--width`, `--combine` (all inputs into one image using the style's
  layout), `--help`.
- Errors print one line to stderr and return 2 (bad arguments) or 1
  (unreadable input / write failure). Never overwrite an input; add
  ` 2`, ` 3`… to clash names.
- `.wallpaper` backdrop in the CLI falls back to the default gradient.

**Tests.**
- `ShotStyleTests`: Codable round trip of every enum case; built-ins
  decode; `StyleStore` add/remove/rename/auto-style cleared on delete with a
  throwaway `UserDefaults(suiteName:)`.
- `ShotComposerTests` with synthetic images (fill a 200×100 CGContext):
  `.fit` canvas = content + 2×padding; `.pixels(1600, 900)` returns exactly
  1600×900; `.aspect(1,1)` is square; row of two images is wider than one;
  `.none` backdrop leaves corner pixels transparent; solid backdrop corner
  pixel equals the colour; `contentInsets` for `.phone` grows the size;
  empty input returns nil.
- `StyleCommandTests`: parse success and each error; `run` on a temp PNG
  writes `… styled.png` and returns 0; JPEG output has no alpha.

**Acceptance.** `swift test --filter "ShotComposerTests|ShotStyleTests|StyleCommandTests"`
passes; nothing outside the Styling folder and the three test files is
changed.

---

## P2 — Screenshot OCR made reachable (wave 1, Haiku)

**Goal.** Text and QR codes from any part of the screen in one shortcut,
from the menu bar, from the clothesline and from the editor, in any
language Vision supports.

**Files.** `Screenshot/TextRecognizer.swift`, new `Screenshot/OCRText.swift`,
`Screenshot/ScreenshotModule.swift`, `Clothesline/CardMenu.swift`,
`Clothesline/ClotheslineController.swift`, new test `OCRTextTests.swift`.
Do **not** change the signature of `TextRecognizer.lines(in:)`; the editor
and `ScreenshotBenchmark` call it.

**Changes.**
1. `TextRecognizer`:
   - In `lines(in:)` set `request.automaticallyDetectsLanguage = true`
     (keep `.accurate`, keep language correction).
   - Add `public static func recognize(in image: CGImage) async throws -> OCRResult`
     that runs `VNRecognizeTextRequest` and `VNDetectBarcodesRequest`
     (symbologies: `.qr, .aztec, .pdf417, .dataMatrix, .code128, .ean13`)
     in **one** `VNImageRequestHandler.perform([...])`.
   - `public struct OCRResult: Sendable { lines: [TextLine]; codes: [String] }`
     (`codes` = `payloadStringValue`s, de-duplicated, in order found).
2. `OCRText` (pure, tested):
   - `static func readingOrder(_ lines: [TextLine]) -> [TextLine]`: sort
     top-to-bottom by box `maxY` (Vision boxes are bottom-left origin),
     grouping lines whose vertical centres differ by less than half the
     median line height into one row, each row left-to-right.
   - `static func text(_ result: OCRResult) -> String`: ordered lines joined
     by `\n`; if there are codes, append a blank line and each code on its
     own line. **If there is no text and exactly one code, return just the
     code** (so scanning a QR copies the link).
3. `ScreenshotModule`:
   - New `Purpose.text` and action
     `action("screenshot.text", "Capture Text", keyCode: 17)` (Control-Option-Shift-T),
     symbol `text.viewfinder`. It opens the region overlay
     (`startOverlay(.region, purpose: .text)`), captures the region, runs
     `TextRecognizer.recognize`, copies `OCRText.text(...)` with
     `ScreenshotOutput.copyText`, and plays `Tink`. It does **not** save a
     file, hang a card or add the image to history (the copied text reaches
     clipboard history through the normal pasteboard watcher).
   - Nothing found: show the existing alert "No text or code was found in
     that area."
   - Make the editor's Copy Text (`copyRecognizedText`) use
     `recognize` + `OCRText.text` too.
   - `warmUpNaming()` is fine to call for `.text` (drops the line). Do not
     prewarm the naming model for `.text`.
4. Clothesline: add `CardMenuItem.copyText` ("Copy Text",
   `text.viewfinder`) after Copy. In `ClotheslineController`, add
   `public var onCopyText: ((URL) -> Void)?` and call it for that item.
   `ScreenshotModule.init` sets it to load the file's image and reuse
   `copyRecognizedText`.

**Edge cases.** Region smaller than 8×8 points: treat as cancelled (the
overlay already ignores tiny drags; check). Permission missing: existing
`ensurePermission()`. Recognition error: existing `report(_:)`.

**Tests (`OCRTextTests`).** Two-column / out-of-order lines come back in
reading order; lines on the same row are left-to-right; text + QR output
format; only-QR returns the bare payload; empty result returns "".

**Acceptance.** Tests pass. Manual (if you can run the app,
`scripts/build.sh dev && open build/UltraMac-Dev.app`): Control-Option-Shift-T,
drag over text, paste in TextEdit. The Screenshots submenu in the menu bar
shows "Capture Text ⌃⌥⇧T" with no StatusMenu change.

---

## P3 — Dictation: several trigger keys with layers, stronger glass (wave 1, Sonnet)

**Goal.** Any number of dictation keys at once (fn/🌐 on the built-in
keyboard, F13–F20 or a right-hand modifier on a mechanical keyboard), each
with its own action; and a glassier recorder pill.

**Files.** `Dictation/Settings/DictationSettings.swift`, new
`Dictation/Input/TriggerBinding.swift`, `Dictation/Input/DictationKeyTap.swift`,
`Dictation/DictationController.swift`, `Dictation/DictationModule.swift`,
`Dictation/UI/DictationPage.swift`, `Dictation/UI/DictationHUD.swift`,
`Hub/ShortcutCapture.swift`. Tests: `DictationControllerTests.swift`
(update), new `DictationTriggerTests.swift`. `TriggerStateMachine.swift`
should not need changes; if it does, you own it too.

### Model (`TriggerBinding.swift`)

```swift
public enum TriggerInput: Codable, Hashable, Sendable {
    case modifier(TriggerKey)        // .fn, .rightCommand, .rightOption, .rightControl (never .none)
    case key(keyCode: UInt16)        // a plain key macOS leaves alone
    var title: String                // "fn / 🌐", "Right ⌘", "F13" (via ShortcutCapture.keyName), "Key 123"
    var isAllowedPlainKey: Bool      // F1–F20, Help/Insert (114), keypad Clear (71), ISO § (10)
}
public enum TriggerLayer: Codable, Hashable, Sendable {
    case dictate                      // style chosen by app rules, as today
    case style(id: String)            // always this DictationStyle id
    case editSelection                // same as Edit Selection by Voice
}
public struct TriggerBinding: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID(); var input: TriggerInput; var layer: TriggerLayer = .dictate; var isEnabled = true
}
```

### Settings migration (`DictationSettings.swift`)

- Replace `public var trigger: TriggerKey` with
  `public var triggers: [TriggerBinding] = [TriggerBinding(input: .modifier(.fn))]`.
- In `init(from:)`: if `triggers` is present decode it; otherwise read the
  legacy `trigger` key through a separate `enum LegacyKeys: CodingKey { case trigger }`
  container: `.none` → `[]`, any other → `[TriggerBinding(input: .modifier(old))]`,
  absent → default. Keep `TriggerKey` (still used inside `TriggerInput`).
- Add helpers: `enabledTriggers`, `usesFn: Bool`, `primaryTrigger: TriggerBinding?`
  (first enabled).
- Fix every compile error from removing `trigger` in the files you own
  (`DictationModule.toggleHint`, `DictationPage` lines ~96, 133, 156, 179–182,
  348–352, the controller).

### Key tap (`DictationKeyTap.swift`)

- Add `keyUp` to the event mask.
- `DictationKeyEvent` gains `case keyUp(keyCode: UInt16)` and
  `case key(keyCode: UInt16, isRepeat: Bool = false)` (read
  `.keyboardEventAutorepeat`). Existing `.key(keyCode:)` call sites keep
  compiling.
- `receive` passes keyUp to the handler and returns its swallow decision.

### Controller (`DictationController.swift`)

- Replace `services.isTriggerDown: (TriggerKey) -> Bool` with
  `isInputDown: (TriggerInput) -> Bool`. System version: modifiers use
  `CGEventSource.flagsState(.combinedSessionState).rawValue & key.flagMask != 0`
  (the **device-dependent** bits, fixing the left/right bug); plain keys use
  `CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(code))`.
  Update the test double in `DictationControllerTests`.
- New state `activeBinding: TriggerBinding?`, set on the `.start` /
  `.handsFree` command, cleared on finish/cancel/reset.
- `handle(_:at:)`:
  - `.modifier(code, flags)`: find the enabled binding with
    `.modifier(k)` where `k.keyCode == code`. Down/up from
    `flags & k.flagMask`. Same rules as today (other modifiers held → ignore
    the press; busy → ignore). If a **different** binding's key goes down
    while one is active, treat it as `.otherKey`. Never swallow modifiers.
  - `.key(code, isRepeat)`: if `code` is an enabled plain-key binding:
    swallow (return true); ignore repeats; feed `.keyDown`. Otherwise the
    existing Escape and `.otherKey` logic.
  - `.keyUp(code)`: if it is the active plain-key binding (or any plain-key
    binding while waiting for a second tap), feed `.keyUp` and swallow; else
    return false.
  - Keep the globe-key echo rule (`keyCode == globeKeyCode` and fn is one of
    the bindings).
- Layers: when a recording starts from a binding, apply its layer:
  `.editSelection` starts the same purpose `toggleEdit()` uses;
  `.style(id)` sets a `styleOverrideID` for this take that every
  `StyleResolver.style(...)` call in the controller honours (falls back to
  the resolved style if the id no longer exists). Clear it at the end of
  the take.
- `machine.finishOnPress` = the active binding is fn **or** a plain key
  (keys that are never part of shortcuts). Set it when a binding becomes
  active, not only in `configureMachine()`.
- `settingsChanged`: compare `old.triggers != new.triggers` where it used
  to compare `trigger`.
- `checkForLostRelease` and `waitForTriggerRelease` use the active
  binding's input (no active binding → treat as released).

### Settings UI (`DictationPage.swift`, `DictationKeySection`)

- Section "Dictation Keys": one row per binding: key title, a Picker for
  the layer ("Dictate", each style by name as "Dictate as <Style>",
  "Edit Selection by Voice"), an enabled Toggle, and a More menu (and
  context menu) with "Remove". Below: "Add Key…" opens a small sheet "Press
  the key you want to use" that listens with an `NSEvent` local monitor for
  `.flagsChanged` (fn 63, right modifiers 54/61/62) and `.keyDown` (must
  pass `isAllowedPlainKey`), shows the key, and has Cancel / Add. Refuse a
  key already bound ("Already used for dictation").
- Footnote under the section: "Use fn/🌐 on the built-in keyboard and a
  spare key such as F13 on another keyboard. Keyboards with layers (QMK,
  VIA) can send F13–F20 from any layer."
- Keep "Press twice for hands-free" (global), disabled when no binding.
- The existing fn-key-is-taken warning (`fnKeyFree`) applies when
  `usesFn`.

### Key names (`ShortcutCapture.swift`)

Add `105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18",
80: "F19", 90: "F20", 114: "Help", 71: "Clear"`. Check `MenuKey` in
`StatusMenu.swift` handles "F13"… (it maps `F<n>` to `NSF1FunctionKey + n - 1`,
which is correct up to F35; no edit needed).

### Stronger glass (`DictationHUD.swift`, `Glass` modifier only)

macOS 26 branch:
- Remove the two opaque background fills (`black 0.22`, `white 0.06`).
- Use `.glassEffect(.regular.tint(.black.opacity(0.30)).interactive(), in: shape)`
  so the tint is part of the glass and refraction stays visible.
- Keep the rim, but make it a specular edge: 1.5 pt `strokeBorder` with a
  gradient `white 0.65 → 0.10 → 0.30` top to bottom, plus a soft inner top
  highlight (`shape.fill(LinearGradient(white 0.18 → clear, top → centre))`
  with `.blendMode(.plusLighter)`, `allowsHitTesting(false)`).
- Shadow: `black 0.35`, radius 14, y 6. Check the pill still fits in
  `DictationHUD.margin` (18); raise the margin to 22 if the shadow clips.
- Do not change pill sizes. Reduce Transparency and Increase Contrast
  paths stay as they are. Pre-macOS 26 branch: use `.regularMaterial`
  instead of `.ultraThinMaterial` plus the same rim.
- If white text over a white window is not readable in your judgement,
  raise the tint to 0.38 rather than adding back an opaque fill.

**Tests.**
- `DictationTriggerTests`: legacy JSON `{"trigger":"rightOption"}` decodes
  to one right-⌥ binding; `"none"` → empty; missing → fn; `triggers` round
  trip; `isAllowedPlainKey` accepts F13 (105), rejects A (0) and Space (49).
- `DictationControllerTests` (add): with bindings fn + F13, holding F13
  (`.key(105)` … `.keyUp(105)`) dictates and both events are swallowed;
  autorepeat `.key(105, isRepeat: true)` is swallowed and ignored; a
  `.style(id)` binding records with that style name in `styleName`; holding
  left ⌘ does not count as right ⌘ for `isInputDown` (pure test of the
  mask helper).

**Acceptance.** All dictation tests pass. Existing users' settings keep
their key. Manual: add F13 (or any F key) and fn; both start dictation;
the pill looks like glass over a bright window and over a black desktop.

---

## P4 — Clipboard manager redesign (wave 1, Sonnet)

**Goal.** A clipboard history that is pleasant to browse: list plus
preview, thumbnails, app and time, type filter, quick keys, paste as plain
text, all following `docs/INTERFACE.md`.

**Files.** Everything in `Sources/UltraMacCore/Clipboard/`. New:
`ClipboardFilter.swift`, `ClipboardRowView.swift`,
`ClipboardPreviewView.swift`, `ClipboardFormat.swift`. Tests:
`ClipboardFilterTests.swift`, `ClipboardFormatTests.swift`, plus updates to
existing `Clipboard*Tests`. Keep these APIs unchanged (used by
`ScreenshotOutput`): `ClipboardStore.add(_:now:)`, `store.images.writePNG`,
`ClipboardItem` init.

**Layout** (panel 720×460, resizable down to 560×360; remembers size via
`setFrameAutosaveName("UltraMacClipboard")`):

```
┌ [🔍 Search Clipboard           ] [All|Text|Images|Files|Pinned] ┐
│ PINNED                        │                                  │
│ ▣ thumb  first line…   ⌘1     │   Preview                        │
│ RECENT                        │   (full text, scrollable,        │
│ ▣ icon   first line…   ⌘2     │    or the image fitted,          │
│   Safari · 2 min ago          │    or file icons + paths)        │
│ …                             │   ───────────────────────────    │
│                               │   Safari · Copied 14:05 · 312    │
│                               │   characters      [Paste] [⋯]    │
└ ↩ Paste  ⇧↩ Paste as Plain Text  ⌘P Pin  ⌘⌫ Delete  esc Close ┘
```

- Window: `KeyablePanel`, titled, transparent full-size title bar, window
  background `.regularMaterial` (Liquid Glass comes from the system on
  macOS 26). Opens centred on the screen with the mouse.
- Rows (`ClipboardRowView`): 32×32 leading thumbnail (image thumbnail
  loaded lazily from `ClipboardImageStore`, cached by file name in an
  `NSCache`; file icon via `NSWorkspace.icon(forFile:)`; otherwise the
  source app's icon, from `NSWorkspace.urlForApplication(withBundleIdentifier:)`,
  cached; fallback SF Symbol by kind). Title: first non-empty line, one
  line. Subtitle: `"<App> · <relative time>"` (`RelativeDateTimeFormatter`,
  abbreviated). Trailing: pin glyph if pinned, and `⌘1`…`⌘9` hints for the
  first nine visible rows. Selection uses the system accent
  (`.selectedContentBackgroundColor`) with white text, as today.
- Sections "Pinned" and "Recent" when the filter is All and there are
  pinned items.
- Preview (`ClipboardPreviewView`): text in a selectable scroll view
  (monospaced when `ClipboardFormat.looksLikeCode`), truncated to 20,000
  characters with a "…" footer; image fitted with its pixel size; files as
  a list with icons and paths (missing files shown dimmed with "Missing").
  Footer: source app, copied time (`.shortened` date+time), and a summary
  from `ClipboardFormat.summary` ("312 characters, 48 words", "1200 × 800
  pixels", "3 files"). Buttons: Paste (default) and a More menu.
- More menu and context menu (same items): Paste, Paste as Plain Text,
  Copy, Pin / Unpin, Delete (no confirmation for one item), then a
  separator and "Clear History…" (asks first, destructive, not default,
  keeps pinned items; reuse `Confirm.destructive`).
- Empty states: `ContentUnavailableView` "Nothing Copied Yet", search with
  no results, and per filter ("No Images").

**Keyboard.** ↑/↓ move (wrap off), Return paste, ⇧Return paste as plain
text, ⌘1–⌘9 paste that row, ⌘C copy to the pasteboard and close without
pasting, ⌘P pin/unpin, ⌘⌫ delete, ⌘F focus search, Tab cycles the filter,
Esc closes (clears a non-empty search first). Typing always goes to the
search field. Single click selects; double-click pastes.

**Logic (pure, tested).**
- `ClipboardFilter`: `enum ClipboardFilter: CaseIterable { all, text, images, files, pinned }`
  with `title` and `func matches(_ item: ClipboardItem) -> Bool` (text
  includes rich text); `static func sections(_ items: [ClipboardItem], filter:) -> [(title: String?, items: [ClipboardItem])]`;
  `static func quickIndex(forKeyEquivalent digit: Int, in flat: [ClipboardItem]) -> Int?`.
- `ClipboardStore.items(matching:kinds:pinnedOnly:limit:offset:)`: add the
  `kinds: Set<ClipboardItemKind>?` and `pinnedOnly: Bool = false`
  parameters, filtered in SQL on the existing `kind` / `pinned` columns.
  Keep the old signature working (default arguments).
- `ClipboardFormat`: `firstLine(_:)`, `summary(for:)`,
  `looksLikeCode(_:)` (has `{`/`;`/leading indentation on ≥ 3 lines, or a
  shebang), `relative(_ date:, now:)`.
- `ClipboardPaster.paste(_:asPlainText:)`: plain text writes only
  `.string` (rich text → its `plain`; files → their paths joined by
  newlines; images ignore the flag). Keep existing `paste(_:)` behaviour.

**Edge cases.** Image file missing on disk → placeholder icon, preview says
"Image no longer available", Paste disabled. Very long single-line text
→ row truncates tail. Store failure → keep the last list, show nothing
broken. Deleting the selected row selects the next one. Search and filter
reset the selection to the top. 200 items render without lag (lazy stack,
thumbnails loaded off the main thread with `Task.detached` +
`CGImageSourceCreateThumbnailAtIndex`, max 64 px).

**Tests.** Filter matching per kind; sections with/without pinned; quick
index bounds; store kind and pinned filters (temp directory store, as in
`ClipboardStoreTests`); `ClipboardFormat` summaries and `looksLikeCode`;
plain-text representations from the paster (`ClipboardPaster.representations`
or a new pure helper).

**Acceptance.** `swift test --filter Clipboard` passes. ⌘⇧V opens the new
panel; every command above works from keyboard, More menu and context menu.

---

## P5 — Optimiser: faster, automatic, with real statistics (wave 1, Sonnet)

**Goal.** Fix the bugs in the audit, process files in a bounded background
queue, catch up after the app was off, and show what it has done.

**Files.** Everything in `Sources/UltraMacCore/Optimiser/`. New:
`Optimiser/Service/OptimiserQueue.swift`, `Optimiser/Pipeline/XattrCopy.swift`,
`Optimiser/Dashboard/OptimiserStats.swift`. Tests: update
`OptimiserServiceTests`, `SavingsSummaryTests`, `ImagePipelineTests`; new
`OptimiserQueueTests`, `XattrCopyTests`, `OptimiserStatsTests`.

**Fixes and changes.**
1. **Own files.** Remove `kFSEventStreamCreateFlagIgnoreSelf`. Loops are
   already prevented by hidden temp names (`.ultramac-*`, skipped as
   hidden) and the `com.ultramac.optimised` marker (skipped as
   `alreadyOptimised`). Add a test that a marked file is skipped.
2. **Keep xattrs.** `XattrCopy.copyAll(from:to:)` copies every extended
   attribute (`listxattr`/`getxattr`/`setxattr`, `XATTR_NOFOLLOW`) except
   `com.ultramac.optimised` (set afterwards anyway). Call it in
   `ImagePipeline` on the final temp file **before** `replaceItemAt` and
   before the move for conversions. Test: a file with
   `com.apple.metadata:kMDItemIsScreenCapture` and a custom attribute keeps
   both after `process`.
3. **Bounded queue off the main thread.** `OptimiserQueue` (an `actor`)
   holds pending jobs (`path`, `ruleID`, `isBacklog`), de-duplicates by
   path, and runs at most `maxConcurrent` jobs
   (`min(4, max(1, activeProcessorCount / 2))`). Each job runs in
   `Task.detached(priority: .utility)`: settle wait, facts, decide, pipeline.
   Change `ImagePipeline` from `actor` to a `Sendable` `struct` (its state is
   immutable; each job uses its own temp files) so jobs really run in
   parallel. The service (MainActor) only enqueues and receives results.
4. **Low Power Mode / heat.** While `ProcessInfo.isLowPowerModeEnabled` or
   `thermalState >= .serious`, `maxConcurrent` is 1 and backlog jobs wait.
   Listen to `NSProcessInfoPowerStateDidChange` and
   `ProcessInfo.thermalStateDidChangeNotification`.
5. **Flood guard queues instead of dropping.** Over `maxFilesPerBurst`,
   files stay queued and run one at a time after a 2 s pause per file;
   notice: "Many new files in <folder>. Working through 37 more."
6. **Backlog is quick.** A file whose modification date is more than 5 s
   old is checked once and not put through the settle wait.
   `processExisting` uses `.skipsPackageDescendants` and `.skipsHiddenFiles`,
   and enqueues only regular files.
7. **Catch-up.** Persist each rule's last FSEvents id
   (`FSEventStreamGetLatestEventId`) in `funmac.optimiser.eventIDs`
   (`[ruleID: UInt64]`) on stop and every 60 s. On start, create the
   stream with `sinceWhen` = stored id when present and not greater than
   `FSEventsGetCurrentEventId()`; otherwise "now". Ignore events for files
   older than the rule's creation (store `createdAt` on `FolderRule`,
   optional for old data) and older than 7 days. Handle
   `kFSEventStreamEventFlagHistoryDone` (ignore) and
   `kFSEventStreamEventFlagMustScanSubDirs` (enqueue a backlog scan of that
   folder).
8. **Ledger writes are batched.** `LedgerStore.append` marks dirty and
   saves at most every 2 s (and on `flush()`, called from `stop()`).
9. **Time spent.** Add `durationSeconds: Double?` to `SavingsRecord`
   (optional, so old ledgers decode) and fill it in the pipeline.
10. **Skipped counts.** The service keeps `skipCounts: [SkipReason: Int]`
    (persisted in `funmac.optimiser.skipCounts`, reset with "Clear
    History…") so the dashboard can say why files were left alone.

**Statistics (`OptimiserStats.swift`, pure, + dashboard).**
```swift
public struct OptimiserStats: Equatable, Sendable {
    var filesOptimised: Int; var bytesSaved: Int64; var averageReduction: Double   // replaced only
    var timeSpent: TimeInterval; var biggestWin: SavingsRecord?
    var byFolder: [(folder: String, files: Int, bytesSaved: Int64)]                  // sorted by bytesSaved desc
    var thisWeek: Int64; var lastWeek: Int64
    static func from(_ records: [SavingsRecord], now: Date, calendar: Calendar) -> OptimiserStats
}
```
Dashboard (`OptimiserSettingsView`) top section "Savings":
- A row of four figures (large `.title2` numbers, `.secondary` captions):
  "Saved" (total bytes), "Files" (optimised), "Average" (reduction %),
  "This week" (with "↑ 12% on last week" or "↓ …" caption).
- Live status line: "Working on 3 files…" / "Watching 2 folders" /
  "Paused" / "Paused while Low Power Mode is on", from the service.
- Existing 14-day chart, then "By folder" rows, then "Biggest win:
  Screenshot 2026-12-03.png, 4.1 MB → 0.9 MB".
- "Left alone" disclosure: skip reasons with counts (only non-zero).
- Empty state (no rules): text "Ultra Mac shrinks images in folders you
  choose, as they arrive." and a button "Add Screenshots Folder", which
  adds a rule for `ScreenshotSettings.saveFolder()` with one automation
  `optimise(.nearLossless)` keeping the format, plus the existing "Add
  Folder…" control.

**Menu bar.** Give `OptimiserModule` one action: id `optimiser.pause`,
title "Pause or Resume Optimising", symbol `pause.circle`, no default
shortcut, `run` toggles `OptimiserService.shared.setPaused`. (It shows up in
the menu bar automatically.)

**Tests.** Queue: never more than `maxConcurrent` jobs at once (inject a
job closure that records concurrency); duplicate paths enqueued once;
overflow is delayed, not dropped. XattrCopy as above. Pipeline: marker set
and xattrs kept; `durationSeconds` > 0. Stats: averages, week comparison,
by-folder ordering, old records without `durationSeconds` decode.
`FolderWatcher`: a file this process writes into a watched temp folder is
reported (no IgnoreSelf); wait up to 5 s for the callback.

**Acceptance.** `swift test --filter "Optimiser|SavingsSummary|ImagePipeline|Xattr"`
passes. Dropping 200 PNGs into a watched folder keeps the UI responsive and
processes all 200.

---

## P6 — Styling editor and wiring (wave 2, Sonnet; after P1 and P2)

**Goal.** Make P1's engine usable: a style editor window, entry points,
auto-apply after capture, saved styles management, multi-image combine and
the command-line hook.

**Files.** New `Screenshot/Styling/StyleEditorView.swift`,
`Screenshot/Styling/StyleEditorController.swift`; edit
`Screenshot/ScreenshotModule.swift`, `Screenshot/CaptureEditor.swift`,
`Screenshot/ScreenshotSettingsView.swift`, `Clothesline/CardMenu.swift`,
`Clothesline/ClotheslineController.swift`, `Sources/UltraMac/main.swift`.
You may fix bugs in P1's Styling files; note them in your report.

**Style editor window** (`StyleEditorController`, like
`CaptureEditorController`: titled, resizable, unified toolbar, floating,
min 860×560):
- Left: live preview of `ShotComposer.render` at preview scale (render
  off the main thread in a `Task.detached`, cancel the previous render,
  debounce 60 ms; show a `ProgressView` only if a render takes > 200 ms).
  Checkerboard behind transparent backdrops.
- Right: inspector `Form` (grouped):
  - "Style": Picker of saved styles; More menu with "Save as New Style…",
    "Rename…", "Delete…" (asks first), "Use Automatically After Capture"
    (checkmark state).
  - "Background": segmented None / Colour / Gradient / Wallpaper / Blur;
    `ColorPicker`s for colour and gradient stops (2–3), a row of 6
    gradient swatches, angle slider for gradients.
  - "Layout": Padding, Corners, Shadow sliders; Frame picker (None,
    Window, Window (Dark), Browser, Browser (Dark), Phone, Tablet,
    Laptop); a "Page title" text field when a browser frame is on; Canvas
    picker from `CanvasSize.presets` plus "Custom…" (width × height
    fields); for 2+ images, Arrangement (Row, Column, Grid) and Spacing.
  - "Export": Format (PNG, JPEG), JPEG quality, Size (Original, Width…,
    Long Edge…, 1×/2×/3×).
- Footer buttons: "Copy" (⌘C), "Save…" (⌘S, `NSSavePanel` with the right
  extension, default folder = screenshot folder), "Done" (default; keeps
  the style edits in `StyleStore` when a saved style was edited).
- Edits to a built-in style become a new unsaved working style until "Save
  as New Style…".
- Wallpaper: `NSWorkspace.shared.desktopImageURL(for:)` for the screen with
  the window; load first frame with ImageIO; if it fails, the composer's
  gradient fallback is used and a caption says "Could not read the
  wallpaper".

**Entry points.**
1. Editor toolbar button "Style…" (`paintpalette`): add
   `style: (CGImage) -> Void` to `EditorActions`; ScreenshotModule opens
   the style editor with the rendered (annotated) image.
2. Clothesline card menu "Style…" (after Copy Text): add
   `onStyle: ((URL) -> Void)?` to `ClotheslineController`.
3. Module action `screenshot.style` "Style Screenshots…" (no default
   shortcut): `NSOpenPanel`, multiple image files, starting in the
   screenshot folder; opens the editor with all of them (combine). Max 12;
   more → alert.
4. **Auto-apply.** In `ScreenshotModule.deliver`, when
   `StyleStore.autoStyle` is set and the kind is region, window, full screen
   or scroll (not cut-out, not text): render once with the auto style
   (for `.window` captures, a window/browser frame becomes `.none`), then
   copy, save, hang and add to history **the styled image**. Saving uses
   the kind's format, except that a result with transparency (backdrop
   None) is always saved as PNG. Rendering failure → deliver the plain
   capture.
5. Settings (`ScreenshotSettingsView`): new Section "Styling": Picker
   "Style after each capture" (None + saved styles) and a button "Edit
   Styles…" that opens the editor on a sample image (the latest file in
   the save folder, or a generated placeholder).
6. **Command line** (`main.swift`): before `NSApplication.shared`, add
   ```swift
   let arguments = Array(CommandLine.arguments.dropFirst())
   if StyleCommand.isStyleInvocation(arguments) { exit(StyleCommand.run(arguments)) }
   ```
   (must come before `atexit` cursor code and `app.run()`).

**Edge cases.** Huge scrolling captures (e.g. 2,000×20,000 px): preview
renders at a scale whose long edge ≤ 2,400 px; export renders at full size.
Images with different scales in one combine: lay out by pixel size. Editor
closed mid-render: cancel the task. Deleting the style that is
auto-applied clears the setting (P1 already does this).

**Tests.** UI is not unit tested. Add to `ShotComposerTests` (you may) a
test for the "window capture drops window frame" helper if you add one as
a pure function (recommended: `static func effectiveStyle(_ style: ShotStyle, for kind: CaptureKind) -> ShotStyle`
in a small pure file you create, e.g. `Screenshot/Styling/AutoStyle.swift`,
with tests in a new `AutoStyleTests.swift`).

**Acceptance.** `swift build` and `swift test` pass. Manual: set an auto
style, Control-Option-Shift-4, the copied image and the saved file are
styled. From Terminal:
`build/UltraMac-Dev.app/Contents/MacOS/UltraMac-Dev --style Clean ~/Desktop/shot.png`
writes `shot styled.png` and exits 0 without showing the app.

---

## P7 — Integration and docs (wave 3, Haiku; after P6)

**Goal.** Tie it together, update the docs, prove the whole thing builds.

**Files.** `Module/ModuleCatalog.swift`, `Tests/UltraMacCoreTests/ModuleCatalogTests.swift`,
`TODO.md`, `docs/INTERFACE.md`, `README.md`.

**Steps.**
1. `ModuleCatalog` summaries: Screenshots →
   "Capture regions, windows, full screens or scrolling areas. Annotate,
   style with backgrounds and frames, and copy text or QR codes."
   Clipboard → mention preview and plain-text paste. Optimiser → "…in the
   background, and shows what it saved." Edit only the catalog; the
   modules' own `summary` strings are not yours (no test compares them).
2. `TODO.md`: tick the done items under "Improve what exists" for the six
   in-scope features; under Screenshot styling leave "Shortcuts actions"
   unticked with a note: "Command-line `--style` mode instead; App Intents
   needs Xcode's metadata step, deferred." Replace each "Today:" line that
   is now out of date.
3. `docs/INTERFACE.md`: add rows "Clipboard" (list + preview, More menu,
   keyboard) and "Style editor" (preview + inspector, Save…/Copy/Done).
   Update the "Recorder" row to say the glass is tinted Liquid Glass.
4. `README.md`: add one line each for screenshot styling, Capture Text and
   the `--style` command (only if README has a features list; otherwise
   skip).
5. Run `swift build`, `swift test`, then `scripts/build.sh dev`. Fix only
   compile or test failures in your files. For failures elsewhere, report
   file, test name and error.

**Acceptance.** All tests pass, `scripts/build.sh dev` succeeds, report
lists anything that needs a human check on screen (glass look, clipboard
panel, style editor, Capture Text).

---

## Manual checks for the owner after P7

- Dictation pill over a white page, a photo and a black desktop.
- fn on the MacBook keyboard and F13 (or chosen key) on the mechanical
  keyboard both dictate; a style layer uses its style.
- ⌘⇧V clipboard: preview, ⇧Return plain text, ⌘1–9.
- ⌃⌥⇧T Capture Text on English and non-English text and a QR code.
- Auto style after capture; Style Screenshots… with three files; CLI.
- Optimiser: add Screenshots folder, take screenshots, see them shrink and
  the stats move; quit, drop files in, relaunch, they get processed.
