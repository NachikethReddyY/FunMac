# FunMac Shell + "Poke" Module Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the minimal FunMac menu bar shell (panel, window, hotkeys, overlays, module registry) and its first real action, **Poke**: a cursor highlighter that turns the pointer into an SF Symbols hand that taps on every click.

**Architecture:** Swift Package with a testable library target `FunMacCore` (all logic) and a thin executable `FunMac` (AppKit shell). AppKit owns the `NSStatusItem`, `NSPanel` and overlay windows; SwiftUI draws the UI inside. Modules implement `FunModule` and get host services (hotkeys, overlays) through `ActionContext`.

**Tech Stack:** Swift 6.x, SwiftUI + AppKit, Carbon `RegisterEventHotKey` (hotkeys, no permission), `NSEvent` global monitors (mouse, no permission), `CGEventTap` (Presentation Mode only, needs Accessibility), XCTest.

**Spec:** `docs/DESIGN.md` (draft v0.2). Reference product: pokeyapp.com (a paid app). We implement the *idea* only: own name, own artwork (SF Symbols), no copied assets, sounds or code.

## Global Constraints

- Min macOS 15; `LSUIElement` true (no Dock icon) except while the expanded window is open. `[my call]`
- Package name `FunMac`; library target `FunMacCore`, executable target `FunMac`, test target `FunMacCoreTests`.
- Module naming in UI: **Poke** (never "Pokey").
- All icons are SF Symbols. Hand style symbols: `hand.point.up.left.fill`, `pawprint.fill`, `cursorarrow`.
- No network, no analytics. Permissions requested only when the feature that needs them is first used.
- Idle cost: Poke disabled = zero event monitors, zero windows.
- Commits: Conventional Commits; trailer `Co-Authored-By: Claude Sonnet 5.5` (no email).
- Needs full Xcode installed to run `swift test` (XCTest). Install Xcode first (see DESIGN.md section 8).

## Review Focus

- Multiple displays with different scale factors (Retina next to external): hand must stay under the cursor on each.
- Display plugged/unplugged or arrangement changed while Poke is on: overlays rebuild, no orphan windows.
- Presentation Mode swallows clicks: user must always have an exit (hotkey `⌃⌥T`, menu bar region exempt, auto-off failsafe).
- Event tap disabled by the system (timeout / user input): re-enabled or Presentation Mode turned off cleanly.
- Accessibility permission denied: Presentation Mode refuses to start and says why; normal Poke still works.
- Very fast clicking (20+ clicks/second): no unbounded animation queue or memory growth.
- Full-screen apps and other Spaces: hand still visible.
- Two modules claiming the same hotkey: second registration is rejected with a clear error, first keeps working.

---

## File Structure

```
Package.swift
Resources/Info.plist                      LSUIElement, bundle id, min OS
scripts/build.sh                          swift build -> build/FunMac.app (+ ad-hoc codesign)
Sources/FunMacCore/
  Module/FunModule.swift                  FunModule, FunAction, ActionContext, KeyCombo
  Module/ModuleRegistry.swift             registration + persisted enabled state
  Services/HotkeyRegistry.swift           pure conflict logic
  Services/HotkeyService.swift            Carbon wrapper, uses HotkeyRegistry
  Services/OverlayGeometry.swift          pure coordinate math
  Services/OverlayService.swift           one click-through panel per screen
  Poke/MoodCurve.swift                    pure mood -> animation params
  Poke/ClickRateTracker.swift             pure click-rate boost
  Poke/PokeSettings.swift                 persisted settings
  Poke/PokeEngine.swift                   cursor + click source -> overlay view state
  Poke/PokePointerView.swift              SwiftUI hand + tap animation
  Poke/PokeSound.swift                    tap sound
  Poke/PresentationMode.swift             CGEventTap swallow + failsafe
  Poke/PokeModule.swift                   FunModule conformance, settings view
Sources/FunMac/
  main.swift, AppDelegate.swift           bootstrap
  StatusItemController.swift, PanelController.swift, MainWindowController.swift
Tests/FunMacCoreTests/                    one test file per pure type above
.github/workflows/ci.yml                  macos runner: swift build + swift test
```

---

### Task 1: Package skeleton, menu bar icon, bundle script

**Files:**
- Create: `Package.swift`, `Resources/Info.plist`, `scripts/build.sh`, `Sources/FunMac/main.swift`, `Sources/FunMac/AppDelegate.swift`, `Sources/FunMac/StatusItemController.swift`, `Sources/FunMacCore/FunMacCore.swift` (placeholder `public let funMacVersion = "0.1.0"`), `Tests/FunMacCoreTests/SmokeTests.swift`, `.github/workflows/ci.yml`

**Interfaces:**
- Produces: `StatusItemController(onClick: @escaping () -> Void)` with `func setIcon(symbol: String)`; `funMacVersion: String`.

- [ ] **Step 1: Failing test** `SmokeTests.testVersionIsSemver`: `XCTAssertNotNil(funMacVersion.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression))`.
- [ ] **Step 2:** `swift test` -> FAIL (symbol missing).
- [ ] **Step 3:** Create `Package.swift` (platforms `.macOS(.v15)`, targets as in Global Constraints) and `FunMacCore.swift`.
- [ ] **Step 4:** `swift test` -> PASS.
- [ ] **Step 5:** Implement `StatusItemController` (`NSStatusBar.system.statusItem(withLength: .variableLength)`, button image `NSImage(systemSymbolName: "sparkles", ...)`), `AppDelegate` (`NSApp.setActivationPolicy(.accessory)`), `main.swift`. `build.sh` copies the executable into `build/FunMac.app/Contents/MacOS`, copies `Info.plist`, runs `codesign --sign - --force`.
- [ ] **Step 6:** Run `./scripts/build.sh && open build/FunMac.app`. Expected: sparkles icon in menu bar, no Dock icon; clicking logs "clicked".
- [ ] **Step 7:** `ci.yml` on `macos-latest`: `swift build` and `swift test`. Commit `feat: add package skeleton and menu bar icon`.

### Task 2: Module contract and registry

**Files:** Create `Sources/FunMacCore/Module/FunModule.swift`, `ModuleRegistry.swift`; Test `Tests/FunMacCoreTests/ModuleRegistryTests.swift`

**Interfaces:**
- Produces:
  - `public struct KeyCombo: Hashable, Codable { public var keyCode: UInt32; public var modifiers: UInt32 }`
  - `public struct FunAction { id: String; title: String; symbol: String; defaultShortcut: KeyCombo?; run: @MainActor (ActionContext) -> Void }`
  - `public protocol FunModule: AnyObject { var id: String {get}; var name: String {get}; var symbol: String {get}; var actions: [FunAction] {get}; func start(context: ActionContext); func stop() }`
  - `@MainActor public protocol ActionContext { var hotkeys: HotkeyServing {get}; var overlays: OverlayServing {get} }` (protocols defined in Tasks 3/4; use empty forward protocols here).
  - `public final class ModuleRegistry { init(defaults: UserDefaults); func register(_ m: FunModule); var all: [FunModule]; func isEnabled(_ id: String) -> Bool; func setEnabled(_ id: String, _ on: Bool) }`

- [ ] **Step 1: Failing tests:** `testNewModuleIsDisabledByDefault`; `testEnableCallsStartOnce` (fake module counts `start`/`stop`; enabling twice calls `start` once); `testEnabledStatePersistsAcrossRegistries` (same `UserDefaults(suiteName:)`, new registry sees it enabled); `testDuplicateIdRejected` (second `register` with same id is ignored, `all.count == 1`).
- [ ] **Step 2:** Run `swift test --filter ModuleRegistryTests` -> FAIL.
- [ ] **Step 3:** Implement. Persist as `[String]` of enabled ids under key `funmac.enabledModules`.
- [ ] **Step 4:** Run -> PASS. **Step 5:** Commit `feat(core): add module contract and registry`.

### Task 3: Global hotkeys

**Files:** Create `Services/HotkeyRegistry.swift`, `Services/HotkeyService.swift`; Test `HotkeyRegistryTests.swift`

**Interfaces:**
- Produces: `public protocol HotkeyServing { func register(_ combo: KeyCombo, owner: String, handler: @escaping () -> Void) throws -> HotkeyToken; func unregister(_ token: HotkeyToken) }`; `public enum HotkeyError: Error { case conflict(owner: String), systemRejected(OSStatus) }`; `HotkeyRegistry` (pure, no Carbon): `claim(_:owner:) throws -> HotkeyToken`, `release(_:)`.

- [ ] **Step 1: Failing tests:** `testSecondClaimOfSameComboThrowsConflictNamingFirstOwner`; `testReleaseFreesComboForReuse`; `testDifferentCombosCoexist`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement `HotkeyRegistry`, then `HotkeyService` wrapping `RegisterEventHotKey`/`UnregisterEventHotKey` + one `InstallEventHandler`, delegating claims to the registry and mapping non-zero `OSStatus` to `.systemRejected`.
- [ ] **Step 4:** PASS. **Step 5:** Manual: register `⌃⌥H` in `AppDelegate`, press it from another app, see log line. **Step 6:** Commit `feat(core): add global hotkey service`.

### Task 4: Overlay service (one click-through panel per screen)

**Files:** Create `Services/OverlayGeometry.swift`, `Services/OverlayService.swift`; Test `OverlayGeometryTests.swift`

**Interfaces:**
- Produces: `OverlayGeometry.localPoint(global: CGPoint, screenFrame: CGRect) -> CGPoint` (convert AppKit global mouse location to a screen-local point, bottom-left origin preserved); `OverlayGeometry.screenIndex(containing: CGPoint, frames: [CGRect]) -> Int?`; `public protocol OverlayServing { func show<V: View>(id: String, level: OverlayLevel, @ViewBuilder content: @escaping (ScreenInfo) -> V); func hide(id: String) }`; `enum OverlayLevel { case aboveApps, belowApps }`; `struct ScreenInfo { let frame: CGRect; let scale: CGFloat; let index: Int }`.

- [ ] **Step 1: Failing tests:** `testLocalPointSubtractsScreenOrigin` (screen at x=-1440: global (-1000, 200) -> local (440, 200 - frame.minY)); `testScreenIndexPicksFrameContainingPoint` with two side-by-side frames; `testScreenIndexNilWhenOutsideAll`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement geometry, then `OverlayService`: per `NSScreen`, a borderless `NSPanel`, `ignoresMouseEvents = true`, `backgroundColor = .clear`, `level = .screenSaver` for `aboveApps`, `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]`, `sharingType = .readOnly`. Observe `NSApplication.didChangeScreenParametersNotification` and rebuild all panels for active ids.
- [ ] **Step 4:** PASS. **Step 5:** Manual: a test overlay draws a red dot at every screen center; unplug/replug a display -> dots follow. **Step 6:** Commit `feat(core): add per-screen overlay service`.

### Task 5: Panel and expanded window

**Files:** Create `Sources/FunMac/PanelController.swift`, `MainWindowController.swift`, `Sources/FunMacCore/UI/ModuleTile.swift`, `LauncherView.swift`; Modify `StatusItemController`, `AppDelegate`.

**Interfaces:** Consumes `ModuleRegistry`. Produces `LauncherView(registry:onExpand:)`, `MainWindowController.show()` (switches activation policy to `.regular`, back to `.accessory` on close).

- [ ] **Step 1:** Implement `PanelController`: borderless `NSPanel` (320x360), anchored under the status item, closes on resignKey. Content: grid of `ModuleTile` (SF Symbol + name + enable toggle), expand button `arrow.up.left.and.arrow.down.right`.
- [ ] **Step 2:** Implement `MainWindowController`: `NSWindow` with SwiftUI `NavigationSplitView` (sidebar = enabled modules + Settings).
- [ ] **Step 3:** Manual check: icon click opens panel; toggle persists after relaunch; expand shows Dock icon, closing hides it. **Step 4:** Commit `feat(app): add launcher panel and expanded window`.

### Task 6: Poke pure logic (mood, click rate, settings)

**Files:** Create `Poke/MoodCurve.swift`, `ClickRateTracker.swift`, `PokeSettings.swift`; Tests for each.

**Interfaces:**
- Produces:
  - `enum MoodCurve { static func tapScale(mood: Double) -> Double; static func tapAngle(mood: Double) -> Double; static func ringRadius(mood: Double) -> Double }` with `mood` clamped to 0...1. `tapScale` 1.0 -> 1.8; `tapAngle` (degrees) 8 -> 40; `ringRadius` (x pointer size) 0.6 -> 1.6; linear.
  - `struct ClickRateTracker { mutating func record(at: TimeInterval) -> Double }` returns boost 0...0.5: `min(0.5, 0.1 * Double(clicksInLast1s - 1))`.
  - `struct PokeSettings: Codable { var style: PokeStyle (.hand, .paw, .arrow); var colorHex: String; var size: Double (24...96, default 48); var mood: Double (default 0.5); var flashes: Bool; var soundEnabled: Bool; var volume: Double (0...1, default 0.6) }` with `PokeSettings.load(from: UserDefaults)` / `save(to:)`, corrupt data -> defaults.

- [ ] **Step 1: Failing tests:** `testMoodEndpoints` (0 -> 1.0/8/0.6, 1 -> 1.8/40/1.6); `testMoodClampsOutOfRange` (-3 and 7); `testSingleClickHasNoBoost`; `testFiveClicksInOneSecondCapsBoostAt0_5` (five clicks = 0.4 by the formula; more clicks cap at exactly 0.5); `testClicksOlderThanOneSecondDropOut`; `testSettingsRoundTrip`; `testCorruptSettingsFallBackToDefaults`; `testSizeClampedTo24_96`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement. **Step 4:** PASS. **Step 5:** Commit `feat(poke): add mood curve, click rate and settings`.

### Task 7: Poke pointer overlay and tap animation

**Files:** Create `Poke/PokeEngine.swift`, `PokePointerView.swift`

**Interfaces:**
- Consumes: `OverlayServing`, `MoodCurve`, `ClickRateTracker`, `PokeSettings`.
- Produces: `@MainActor final class PokeEngine { init(overlays: OverlayServing, settings: @escaping () -> PokeSettings); func start(); func stop(); func handleClick(at: CGPoint) }`; `@Observable PokeState { var position: CGPoint; var tapCount: Int; var intensity: Double }`.

- [ ] **Step 1: Failing test** (`PokeEngineTests`, with a fake `OverlayServing`): `testStartShowsOverlayAndStopHidesIt`; `testHandleClickBumpsTapCountAndIntensityWithRapidClicks`; `testStopRemovesMonitors` (engine exposes `isMonitoring`).
- [ ] **Step 2:** FAIL. **Step 3:** Implement: `NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown])` plus a local monitor for events inside our own windows; update `PokeState.position` from `NSEvent.mouseLocation`; `PokePointerView` draws the chosen SF Symbol at `OverlayGeometry.localPoint(...)` only on the screen that contains the cursor, rotates by `tapAngle` and scales by `tapScale` on each `tapCount` change (`withAnimation(.spring(duration: 0.12))`), optional expanding ring of `ringRadius * size` when `flashes`.
- [ ] **Step 4:** PASS. **Step 5:** Manual: hand follows cursor across two displays; clicks tap; spam-click -> bigger taps, no lag. **Step 6:** Commit `feat(poke): add cursor-following hand with tap animation`.

### Task 8: Poke module, hotkey toggle, sound, settings UI

**Files:** Create `Poke/PokeSound.swift`, `Poke/PokeModule.swift`, `Poke/PokeSettingsView.swift`; Test `PokeModuleTests.swift`

**Interfaces:** Produces `PokeModule: FunModule` (id `"poke"`, name `"Poke"`, symbol `"hand.point.up.left.fill"`) with actions `poke.toggle` (default `⌃⌥P`) and `poke.presentation` (default `⌃⌥T`, Task 9). `PokeSound.play(volume: Double)` using `NSSound` built-in system sound `"Pop"` (own audio file import is a later enhancement).

- [ ] **Step 1: Failing tests (fake services):** `testToggleActionStartsThenStopsEngine`; `testTogglePersistsNothingWhenDisabledModule`; `testRegistersToggleHotkeyOnStartAndReleasesOnStop`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement; sound plays from `PokeEngine.handleClick` when `soundEnabled` and `volume > 0`; settings view has style picker, `ColorPicker`, size slider, mood slider labelled "Shy finger" ... "In your face", flashes toggle, sound toggle + volume.
- [ ] **Step 4:** PASS. **Step 5:** Manual: panel tile toggles Poke; `⌃⌥P` works from other apps; changes in settings apply live. **Step 6:** Commit `feat(poke): add module, hotkey toggle, sound and settings`.

### Task 9: Presentation Mode (click swallowing) with failsafes

**Files:** Create `Poke/PresentationMode.swift`, `Poke/MenuBarExemption.swift`; Tests `MenuBarExemptionTests.swift`, `PresentationModeTests.swift`

**Interfaces:**
- Produces: `MenuBarExemption.isExempt(point: CGPoint, screenFrames: [CGRect], menuBarHeight: CGFloat) -> Bool` (true if the point is inside the top `menuBarHeight` of any screen); `protocol EventTapping { func start(handler: @escaping (CGEventType, CGPoint) -> Bool) throws; func stop() }` (real impl `CGEventTapper`, fake in tests; handler returns `true` to swallow); `final class PresentationMode { init(tapper: EventTapping, trusted: () -> Bool, maxDuration: TimeInterval = 4*3600, onClick: (CGPoint) -> Void); func enable() throws; func disable(); var isEnabled: Bool }`; `PresentationError.accessibilityNotGranted`.

- [ ] **Step 1: Failing tests:** `testClickInMenuBarIsExempt`; `testClickBelowMenuBarIsNotExempt`; `testEnableThrowsWithoutAccessibility` (and tap never started); `testSwallowsMouseDownUpDraggedButNotKeyboardOrMove`; `testExemptClickPassesThroughAndIsNotSwallowed`; `testSwallowedClickStillForwardsToOnClick` (the tap hides events from the global monitor, so tap must feed Poke); `testAutoDisablesAfterMaxDuration` (injected clock); `testTapDisabledBySystemTriggersReenableOrDisable`.
- [ ] **Step 2:** FAIL. **Step 3:** Implement with `CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, ...)` for mouse down/up/dragged (left, right, other); on `tapDisabledByTimeout`/`ByUserInput` re-enable once, else `disable()`. `enable()` checks `AXIsProcessTrustedWithOptions` (prompt on first use only).
- [ ] **Step 4:** PASS. **Step 5:** Wire action `poke.presentation` (toggle) to `PokeModule`; the same hotkey is registered globally so it works while clicks are swallowed. Show a small overlay badge "Presentation Mode: ⌃⌥T to exit".
- [ ] **Step 6:** Manual: in Keynote/Slides, clicks tap the hand but do not advance slides, keyboard still works, `⌃⌥T` exits, menu bar clicks still work. **Step 7:** Commit `feat(poke): add presentation mode with failsafes`.

### Task 10: Real-cursor hiding spike (timeboxed, throwaway first)

**Files:** Create `docs/spikes/cursor-hiding.md` (findings only)

- [ ] **Step 1:** Try replacing the system cursor so only the hand shows: `CGDisplayHideCursor` plus the private `CGSSetConnectionProperty(..., "SetsCursorInBackground", true)` approach. Record whether it works from a background (accessory) app, across Spaces, and in screen recordings.
- [ ] **Step 2:** Write findings. Decision rule: if reliable, add a "hide real cursor" setting in a follow-up task; if it needs private API that breaks on the latest macOS, **ship without it** (the hand drawn on top of the arrow is the default). Commit `docs: record cursor hiding spike`.

### Task 11: Packaging and docs

**Files:** Modify `README.md`, `docs/DESIGN.md` (mark M1/M2 done, Poke notes), `scripts/build.sh`

- [ ] **Step 1:** README "Build and run" (`./scripts/build.sh`), required permissions table (Poke: none; Presentation Mode: Accessibility), and the "share the entire screen, not one window" caveat.
- [ ] **Step 2:** Confirm CI green on GitHub. Commit `docs: add build instructions and permissions`.

---

## Self-review notes

- **Spec coverage:** menu bar icon, panel, expand window (Tasks 1, 5); module contract and registry (2); global hotkeys (3); overlay layer (4); first action (6-9); Machine setup (constraints, 11). Wallpaper switcher and clipboard drying rack are intentionally **separate follow-up plans**; they reuse Tasks 2-4 unchanged.
- **Open design item carried:** expanded view = normal window (default) until the owner decides otherwise.
- **Legal:** Poke copies Pokey's *concept* only. Do not reuse its name, pointer artwork, sound or marketing copy.
