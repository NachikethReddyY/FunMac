# Clipboard history and screenshot utility — plan

Status: draft for review. Items marked **[my call]** are proposals. Items
marked **[open]** need an answer from the owner before implementation.

## 1. Goal

Two new FunMac modules that reuse the existing shell (menu bar icon,
panel, module catalog, global hotkeys):

1. **Clipboard history.** Remembers everything copied: text, rich text,
   images, file references. Opened by a hotkey, searchable, pasteable.
2. **Screenshot utility.** Fast, sharp region / window / full-screen
   capture with a small set of annotation and utility tools. Every capture
   lands in the clipboard history, so the two modules feed each other.

Out of scope for v1: cloud sync, accounts, video recording (GIF/MP4),
Windows/Linux, App Store distribution.

Both live inside FunMac as one feature area ("Clipboard & Capture"), built
as modules in the existing catalog. They are not separate apps.

## 1a. Reference features to copy

From the owner's list (apps: CleanShot X, Shottr, macshot, Lightshot, and
Maccy for clipboard):

- **Full-screen crosshair guides while selecting a region** (working name;
  the owner remembers it from a video by a creator named "This is E" and
  has not given the exact name yet). Thin horizontal and vertical lines run
  edge to edge through the cursor, so the selection can be aligned to
  content. Closest existing behaviour: Shottr's area capture shows
  crosshairs and guidelines; the standalone CrossHair app (Mac App Store,
  $4.99) draws full-screen cross lines. **[open] Owner to confirm the
  feature name and the video link.**
- **Region selection quality** (from macshot's README): edges snap to strong
  color boundaries while dragging; fixed pixel sizes and aspect ratios.
- **Freeze, zoom and nudge** (from Shottr's start guide): the screen freezes
  at capture so the user can zoom in and nudge the selection with arrow keys.
- **Clipboard history feel** (Maccy): menu-bar list, search-first, pins,
  app exclusions.
- **Tendedero** (https://github.com/alejandrobujan/tendedero, MIT, Swift,
  macOS 14+): combines clipboard history and screenshots on a "line" above
  the screen. Read for: ignoring concealed/transient pasteboard types
  (`ClipboardWatcher.swift`), OCR search with Apple Vision
  (`SearchIndex.swift`), and the drag/click gesture set. It does **not**
  contain crosshair or guide-line code (checked all 30 Swift files), and it
  does not capture the screen itself; it works on screenshots macOS saves.
  So it is a strong reference for the clipboard and OCR parts of Phase 1-3,
  not for region selection.

Not yet researched: Lightshot's specific features and CleanShot X's
guide-line behaviour (search did not return them). Next step, if wanted:
check those two directly.

## 2. Prior art and what to take from it

Clipboard history:

- **Maccy** (MIT, Swift, actively maintained). Menu bar list, search-first,
  pinning, app exclusions, respects "concealed" pasteboard types from
  password managers. Closest match to what is wanted. Best reference to
  read and possibly fork. Source: <https://github.com/p0deje/Maccy>
- **Clipy** (MIT, Swift). Adds snippets. Less maintained recently.
  Source: <https://github.com/clipy>

Screenshot tools:

- **CleanShot X** and **Shottr** are the quality bar (fast region capture,
  annotation, scrolling capture, OCR, pinned floating shots). Both are
  closed source. Shottr is free to use but not open source.
- **ScreenCap** (MIT, Swift, macOS 14+): annotation, OCR, scrolling capture,
  GIF, color picker. Good reference for an open base.
  Source: <https://github.com/8tp/ScreenCap>
- **better-shot** (BSD-3-Clause, Swift): local-first, no telemetry. Good
  reference for the capture/overlay code.
  Source: <https://github.com/KartikLabhshetwar/better-shot>
- **Capso** (Swift, macOS 15+): a CleanShot X alternative. **License
  conflicting in search results (BSL 1.1 vs MIT). Verify the LICENSE file
  before reading or copying anything.**
  Source: <https://github.com/lzhgus/Capso>
- **macshot** (GPL-3.0): has PII auto-redaction, GIF, OCR, scrolling.
  Copyleft, so do not copy code if FunMac stays MIT/proprietary.
- **ksnip** (GPL-3.0, Qt): Flameshot-style. Not a Mac-native design.

**License rule [my call]:** Read MIT/BSD projects freely; copy code only
from MIT/BSD (with attribution). Treat GPL projects (Vorssaint, macshot,
ksnip) as ideas only, same rule the existing design doc uses for Vorssaint.
Pick the license for FunMac itself before any code is copied in.

## 3. Platform facts that shape the design

- **Clipboard change detection.** macOS has no notification for pasteboard
  changes. Poll `NSPasteboard.general.changeCount` about every 0.5 s. This
  is cheap (one integer read) and is what Maccy and similar apps do.
- **Reading a copy.** Read types in priority order, skip types marked
  `org.nspasteboard.ConcealedType` and `org.nspasteboard.TransientType`
  so password-manager copies are never stored.
- **Pasting back.** Write the chosen item to the pasteboard, then post a
  synthetic Cmd+V with `CGEvent`. This needs **Accessibility**. Without it,
  the item is copied and the user presses Cmd+V themselves. Provide that
  fallback.
- **Screen capture.** Use **ScreenCaptureKit** (`SCScreenshotManager`,
  macOS 14+). Do not use `CGWindowListCreateImage`, which is deprecated.
  Needs **Screen Recording** permission.
- **Sharp captures.** Capture at the display's backing scale factor
  (pixels = points x scale) and keep the display's color space (usually
  Display P3). Downsampling a 1x capture on a Retina screen is the usual
  cause of blurry screenshots.
- **Region overlay.** One borderless `NSPanel` per screen at a high window
  level, covering the screen, drawing the dimmed selection with a crosshair
  and a live size readout. Handle multiple displays and Spaces, and Escape
  to cancel.
- **Pasteboard privacy.** Newer macOS versions may show prompts when an app
  reads another app's pasteboard. Test the clipboard poller on the newest
  macOS before assuming it is silent. **[open]** confirm on your macOS version.
- **Deployment target.** The repo targets macOS 15. That covers
  ScreenCaptureKit screenshots and everything else in this plan.

## 4. Architecture

Both modules follow the existing `FunModule` / `ModuleCatalogEntry`
pattern. No new shell code is needed beyond the catalog entries and a
registry for the shared clipboard store.

```
Sources/FunMacCore/
  Clipboard/
    ClipboardModule.swift        FunModule: enable/disable, hotkey, panel view
    PasteboardWatcher.swift      polls changeCount, reads types, emits items
    ClipboardItem.swift          model: kind (text/rtf/image/file), payload, source app, date, pinned
    ClipboardStore.swift         persistence (SQLite via GRDB) + image files on disk
    ClipboardPaster.swift        writes item back, posts Cmd+V (Accessibility-gated)
    ClipboardPolicy.swift        retention, max size, ignored apps, ignored types (pure, testable)
    UI/ClipboardPopupView.swift  searchable list, keyboard-first (arrows, return, esc)
  Screenshot/
    ScreenshotModule.swift       FunModule: hotkeys for region/window/fullscreen
    CaptureService.swift         ScreenCaptureKit wrapper, backing-scale-correct pixels
    SelectionOverlay.swift       per-screen NSPanel, drag/resize selection, dimming
    ScreenshotEditor.swift       annotations (arrow, box, text, blur) on a layer
    OCRService.swift             Vision VNRecognizeTextRequest, copy text
    FloatingShotWindow.swift     "pin" a capture above other windows
Tests/FunMacCoreTests/
  ClipboardPolicyTests, ClipboardStoreTests, PasteboardWatcherTests (fake pasteboard),
  CaptureGeometryTests (selection rect -> pixel rect at scale 1, 2, 3),
  OCRTextOrderTests
```

Key separation: everything that decides *what* to do (policy, geometry,
selection math, retention) is pure Swift and unit-tested. Everything that
touches AppKit, ScreenCaptureKit or CGEvent is a thin adapter, verified by
hand as the existing `NEXT.md` does for Poke.

### Clipboard data flow

1. `PasteboardWatcher` sees a new `changeCount`.
2. It skips concealed/transient types and ignored source apps.
3. It builds a `ClipboardItem`. Images are written to disk; the database
   keeps the path. Text is stored inline up to a size cap.
4. Duplicate of the most recent item? Bump its date instead of adding a row.
5. `ClipboardPolicy` trims history to the retention limit (unpinned only).

### Screenshot data flow

1. Hotkey runs `ScreenshotModule`, which presents one `SelectionOverlay`
   per display.
2. On mouse-up, `CaptureService` captures the selected rect at backing
   scale.
3. Result goes to: clipboard (default), a file (optional), or the
   editor. Every capture also enters `ClipboardStore` as an image item.

## 5. Phases

**Phase 1 — Clipboard MVP (about 1 week of focused work)**
- Watcher for text, RTF, images, file URLs.
- SQLite store, retention limit, pin, delete, clear.
- Popup with search, keyboard navigation, paste (with Accessibility
  fallback to copy-only).
- Ignore concealed types; per-app ignore list in settings.
- Tests: policy, store, watcher against a fake pasteboard.
- Module catalog entry, enabled by default **[my call]** so the feature works
  as soon as it is installed.

**Phase 2 — Screenshot MVP**
- Region capture with the overlay; window and full-screen capture.
- Retina-correct output; copy to clipboard and save PNG to a chosen folder.
- Captures appear in clipboard history.
- Screen Recording permission flow, shown only when the first capture runs.
- Tests: geometry for scale 1/2/3 and multi-display offsets.

**Phase 3 — Editing and utilities**
- Annotations: arrow, rectangle, text, blur/pixelate, numbered steps.
- Pin to screen (floating window). Color picker from screen.
- OCR: select text in a capture, copy it.

**Phase 4 — Power features (the fun list)**
- Scrolling capture (stitch frames; hardest item, timebox it).
- Auto-redact emails, keys and card numbers in OCR text.
- Shareable links or drag-out to other apps.
- Sounds, shutter animation, and other polish from your list.

## 6. Permissions

| Feature | macOS permission | When asked |
| --- | --- | --- |
| Clipboard watch | None | — |
| Paste with Cmd+V | Accessibility | First time paste is used |
| Screenshots | Screen Recording | First capture |
| OCR, annotation, pin | None | — |

Same rule as the existing design: ask lazily, explain why in one sentence.

## 7. Risks

- **Scrolling capture** is the hardest part of this plan. Keep it last.
- **Retina sharpness** is easy to get wrong. Test on a real Retina display
  and check pixel size of output with `sips -g pixelWidth`.
- **Permissions are per code identity.** Use a stable signing identity
  (`CODESIGN_IDENTITY` in `scripts/build.sh`) or Screen Recording and
  Accessibility must be re-granted after every rebuild. The README already
  notes this.
- **Clipboard history holds secrets** if the filters miss something.
  Default retention short; easy "clear history" and "don't record next copy"
  actions.
- **Idle cost.** Polling every 0.5 s must stay near zero CPU. Measure it
  with Activity Monitor before shipping.

## 8. Open questions

1. **[open] Distribution.** Only for you, or will others install it? This
   decides the license and whether GPL code is off the table.
2. **[open] Base or from scratch.** Fork Maccy for clipboard and ScreenCap
   or better-shot for capture, or write from scratch as FunMac modules?
   **[my call]** Write from scratch, using Maccy and better-shot as
   reading references. It keeps FunMac's module shape and avoids importing
   an app's whole lifecycle.
3. **[open] Retention.** How long to keep clipboard history (default
   proposal: 200 items or 14 days, whichever is smaller, pins excluded).
4. **[open] Screenshot save location and format.** Default proposal: PNG to
   `~/Pictures/FunMac`, copy to clipboard as well.
5. **[open] Your list.** The original request mentioned a large list of
   ideas. Add it here as `docs/superpowers/plans/ideas.md` so Phase 4 can be
   built from it.

## 8a. Phase 1 implementation steps (clipboard MVP)

Drafted with OpenCode's `opencode/seaglass-alpha-free` model, then checked
against the real `FunModule`, `ModuleCatalog` and `ModuleEnvironment`
code. Corrections from that check are included below. TDD throughout:
write the listed tests, watch them fail, then implement. Pure logic stays
in `FunMacCore` apart from AppKit adapters.

Verified facts this depends on:
- `FunModule` needs `id`, `name`, `symbol`, `actions`, `start(context:)`,
  `stop()`. `summary`, `category`, `enabledByDefault`, `settingsView` have
  defaults. `ModuleCategory` has `keyboard`, `pointer`, `fun`.
- `ModuleCatalog.all` is currently `[poke, hyper]`.
- `ModuleEnvironment` carries shared services (cursor hider, Hyper Key).
  The clipboard store must be added there, or the module cannot be built.

**Step 1 — Dependency.** Add GRDB to `Package.swift`: a package dependency
on `https://github.com/groue/GRDB.swift.git` at the latest 7.x release
(look it up at implementation time; do not guess), and `"GRDB"` on the
`FunMacCore` target. Build with `swift build` before anything else.

**Step 2 — Model and policy** (`Clipboard/ClipboardItem.swift`,
`Clipboard/ClipboardPolicy.swift`).
- `ClipboardPayload`: `.text`, `.richText(rtf:plain:)`, `.image(fileName:width:height:)`,
  `.files([URL])`. Image bytes are PNG on disk, not in the database.
- `ClipboardPolicy`: `retentionLimit` 200, `retentionDays` 14,
  `maxTextBytes` 1_000_000, `ignoredBundleIDs`, `ignoredTypes`. Concealed
  and transient types are always ignored.
- Pure functions: `shouldIgnore`, `cappedText`, `trim` (pinned items exempt),
  `isDuplicateOfMostRecent`.
- Tests first: concealed/transient always skipped; bundle IDs match
  case-insensitively; nil source app allowed; byte cap; trim keeps pinned and
  drops oldest unpinned past the limit or the age limit; duplicate check
  compares kind and payload.

**Step 3 — Store** (`Clipboard/ClipboardStore.swift`,
`Clipboard/ClipboardImageStore.swift`). GRDB `DatabasePool` in
`~/Library/Application Support/FunMac/Clipboard/`, PNGs in `images/`.
- Table `clipboard_items`; ordering pinned first, then `lastUsedAt` descending.
- Search: case-insensitive substring over `searchText`.
- `add` bumps the most recent item when it is a duplicate, otherwise inserts
  and trims. `delete` and `clear` remove image files too.
- Tests first, with a temporary directory and an in-memory store: each kind
  round-trips; duplicate bump creates no row; pinned survives trim; deleting
  removes the PNG; search covers source app name; contents survive reopen.

**Step 4 — Pasteboard watcher** (`Clipboard/PasteboardWatcher.swift`,
`Clipboard/SystemPasteboard.swift`).
- `PasteboardReading` protocol, with `SystemPasteboard` for `NSPasteboard.general`
  and a `FakePasteboard` in tests.
- Priority: files, then image (TIFF converted to PNG), then RTF with plain
  text, then plain text. Concealed or transient types, ignored apps and empty
  content are skipped.
- Source app comes from `NSWorkspace.shared.frontmostApplication` at poll
  time. macOS does not report which app owned a copy.
- `start(interval: 0.5)` takes the current `changeCount` as baseline and emits
  nothing. `poll()` does nothing when the count hasn't changed.
- Tests first with `FakePasteboard`: one emission per change; priority order;
  each skip rule; `stop()` halts. The timer itself is not unit-tested.

**Step 5 — Paste back** (`Clipboard/ClipboardPaster.swift`).
- `write(item)` puts the item on the pasteboard. `paste(item)` writes, then
  posts Cmd+V with `CGEvent` (keyCode 9, `.maskCommand`) if Accessibility is
  trusted, returning `.pastedAutomatically`. Otherwise it requests trust and
  returns `.copiedOnly`.
- Tests first with an injected pasteboard, trust check and key poster: each
  kind writes the right types; trusted posts the key; untrusted posts nothing
  and returns `.copiedOnly`; `write` never posts a key.

**Step 6 — Popup** (`Clipboard/ClipboardSearch.swift`,
`Clipboard/UI/ClipboardPopupView.swift`).
- `ClipboardSearch.filter` is pure: empty query returns everything,
  case-insensitive, order kept. Selection movement is also pure, in
  `ClipboardSelection`, so it can be tested.
- Keys: ↑/↓ move, Return pastes, Cmd+Delete deletes, Cmd+P pins, Esc closes.
- Tests first for the pure functions. The SwiftUI view is checked by hand.

**Step 7 — Module and catalog** (`Clipboard/ClipboardModule.swift`; edits to
`Module/ModuleCatalog.swift` and `Module/ModuleEnvironment`).
- `ClipboardModule` conforms to `FunModule` with `enabledByDefault = true`,
  `category = .fun`, and one action, "Open Clipboard History", default
  Cmd+Shift+V. `start(context:)` starts the watcher and keeps the context.
  `stop()` stops it and hides the popup overlay.
- Add `clipboard: ClipboardStore?` to `ModuleEnvironment`, and a
  `ModuleCatalogEntry` `clipboard` factory. Append it to `ModuleCatalog.all`.
- Tests first: the catalog entry exists with a unique ID; `all` contains it;
  the default shortcut is Cmd+Shift+V; `start` then `stop` drives a fake
  watcher with a fake `ActionContext`.

**Manual checks on a real Mac:** copy text, rich text, an image and a file,
and each appears; copy a password from a password manager, and nothing
appears; paste into TextEdit, Notes and Preview; with Accessibility off, the
copy-only hint appears and the permission prompt shows once; pin, delete and
clear survive a restart; idle CPU stays near zero with the 0.5 s poll.

## 9. Verification

Unit tests cover pure logic. Real-device checks, to do on a Mac before
calling a phase done:

- Copy a password from a password manager: it must not appear in history.
- Copy text, rich text, an image and a file: each appears with the right
  preview and pastes correctly into TextEdit, Notes and Preview.
- Capture a region on a Retina display: output pixel size equals selection
  size times scale.
- Capture on a second display and on a display with a different scale.
- Activity Monitor: idle CPU for the whole FunMac process stays low with
  both modules enabled.
