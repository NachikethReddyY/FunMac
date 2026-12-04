# Ultra Mac design (draft v0.2)

Status: draft for review. Items marked **[my call]** are proposals, not
decisions. Items marked **[open]** need an answer from the owner.

## 1. Intent

Make the Mac fun again. Rather than many mini apps, one hub app that
hosts many mini-apps ("modules"). It lives in the menu bar, opens as a
small panel, and expands into a full desktop-style environment.

**Core idea (confirmed by owner):** Ultra Mac is a set of small, tiny
**actions** that enhance the Mac experience and make it fun again. It is
*not* a replacement for full apps. Each feature is one small thing you
trigger (menu bar click or shortcut) and something happens on screen.
Examples planned: wallpaper switcher, clipboard "drying rack", Pokey.
More will follow, so adding one must be cheap.

## 2. Prior art (researched)

[vorssaint/vorssaint-utils](https://github.com/vorssaint/vorssaint-utils)
("Vorssaint") is a free menu bar toolkit, ~37k stars, Swift, GPL-3.0.

What it does well, and what we learn from it:

- **One icon, many features.** A dozen paid-app jobs behind one menu bar
  item. This is the model Ultra Mac follows.
- **Install only what you use.** Features can be installed or
  uninstalled; uninstalled features stop loading and vanish from the UI.
  Settings are kept if reinstalled. Presets bundle common choices.
  Ultra Mac borrows this idea: modules are opt-in.
- **Permissions asked lazily.** Setup requests only what the chosen
  features need.
- **Local-first.** No account, no telemetry.
- **Structure.** Swift Package (no Xcode project), `LSUIElement` agent
  app (no Dock icon), a status item controller, a feature catalog and
  runtime, a Dynamic Island style overlay, many small services.
- **Distribution.** Developer ID signed, notarized, Homebrew cask, DMG.

Differences: Vorssaint is a *utility* toolkit (volume, windows, system
monitor). Ultra Mac is about *fun*: small toys, glanceable widgets and
desktop decoration. Different feel, same shell idea.

**License note:** Vorssaint is GPL-3.0. We study its ideas but do **not**
copy its code. Ultra Mac is written from scratch. **[my call]**

## 3. Goals / non-goals / anti-goals

Goals
- Menu bar icon -> quick panel -> expandable full window.
- Modules are small, isolated, and trivially easy to add.
- Looks native: SF Symbols, system materials, dark/light.
- Everything reproducible from GitHub after a Mac reset.

Non-goals (for v1)
- App Store distribution, accounts, cloud sync, a module marketplace.
- Third-party/untrusted plugins (modules are compiled in for now).

Anti-goals (failure even if it "works")
- Heavy: high idle CPU/RAM. A hub that slows the Mac is not fun.
- Every module forced on by default.
- Requiring a pile of permissions up front.

## 4. Experience

```
 menu bar:  [ ... ]  [ Ultra Mac icon ]  [ wifi ] [ clock ]
                          |
                click     v
              +----------------------+
              |  Ultra Mac        [ ⤢ ] |   <- ⤢ expands to window
              |----------------------|
              |  [pet]  [timer] [fx] |   module tiles (SF Symbols)
              |  [notes][wall]  [+]  |
              +----------------------+
                          |
                expand    v
   +---------------------------------------------------+
   | ● ● ●   Ultra Mac                                    |
   |---------+-----------------------------------------|
   | Home    |                                         |
   | Pet     |        selected module's full UI        |
   | Timer   |                                         |
   | Effects |                                         |
   | Settings|                                         |
   +---------+-----------------------------------------+
```

- The panel and window are the **launcher and manager**, not the main
  experience. The main experience is the action itself: click or hotkey,
  then something happens on screen.
- Panel: small, fast, glanceable. Module tiles + each module's compact view.
- Expanded window: sidebar of installed modules + the module's full view.
- No Dock icon while only the panel is used; **[my call]** show a Dock
  icon only while the expanded window is open, so it behaves like a
  normal window (Cmd-Tab, Mission Control).

## 5. Approaches considered (how to build the shell)

A. **Pure SwiftUI `MenuBarExtra`.** Least code. But limited control over
   panel size, positioning, and animating into a full window; awkward for
   "expand" and for later desktop-layer effects.

B. **AppKit `NSStatusItem` + `NSPanel`, SwiftUI inside. (Recommended)**
   Full control over the panel, window levels, animation, and later a
   desktop-level overlay. SwiftUI still does all the UI. This is the
   approach Vorssaint-style apps use. Slightly more boilerplate.

C. **Electron/Tauri.** Cross-platform, but heavy and not native-feeling;
   works against "fun Mac" and the anti-goal of being heavy.

**Pick: B.** **[my call]**

Project format: **Swift Package + a small `build.sh` that wraps the
executable into `UltraMac.app`**, plus an Xcode project generated or added
later when Xcode is installed. Reason: builds from the terminal, is
diff-friendly, and does not depend on a GUI. **[my call]** If you prefer
a plain Xcode project from day one, say so.

## 6. Architecture

```
Ultra Mac/
  Package.swift
  Sources/Ultra Mac/
    App/        AppDelegate, StatusItemController, PanelController,
                MainWindowController
    Core/       Module protocol, ModuleRegistry, Settings (UserDefaults),
                Permissions helper
    Modules/    HelloModule/, ClockModule/, ...  (one folder each)
    UI/         Shared SwiftUI: ModuleTile, Sidebar, Theme
  Resources/    Info.plist (LSUIElement), entitlements, icons
  scripts/      build.sh, run.sh
  docs/
```

Module contract (sketch). A module is a bundle of one or more
**actions**, plus optional UI:

```swift
protocol FunModule: Identifiable {
    var id: String { get }
    var name: String { get }
    var symbol: String { get }            // SF Symbol name
    var actions: [FunAction] { get }      // things you can trigger
    var panelView: AnyView? { get }       // optional compact UI
    var settingsView: AnyView? { get }    // optional settings
    var menuBarIcon: MenuBarIconSpec? { get } // optional own icon
    func start()                          // when enabled
    func stop()                           // when disabled
}

struct FunAction {
    let id: String
    let title: String
    let symbol: String
    let defaultShortcut: KeyCombo?        // host registers it globally
    let run: (ActionContext) -> Void      // ctx gives overlay + services
}
```

Host services available to every action (the "shell" is mostly this):
- **Global hotkeys:** host owns registration and resolves conflicts.
- **Overlay layer:** transparent, click-through-by-default windows that
  an action can place above or below app windows (a rack, a pet, effects).
  Core from M1, not a later milestone.
- **Optional own menu bar icon** per module, if the owner wants one.
- Settings storage, permissions helper, launch at login.

- `ModuleRegistry` lists all compiled-in modules and which are enabled
  (persisted). Disabled modules are not started and do not appear.
- Modules never touch the menu bar item directly; the host owns it.
- Modules that need permissions (screen recording, accessibility, etc.)
  request them through the host helper, only when first enabled.
- **Desktop decoration modules** (later) get a host-provided overlay
  window at desktop level, behind app windows, click-through by default.
  The window-level plumbing is designed into the host now so it is not a
  rewrite later.

## 7. Parts decided vs left open

Decided by the owner
- One menu bar hub; click for panel, expand to desktop-like window.
- SF Symbols for iconography.
- Repo on GitHub from the start; Mac is being reset.
- First deliverable: design + repo, review before building code.

Answered
1. "Fun" = small actions that enhance Mac apps/experience (see core
   idea). Not widgets, not full-app replacements.

**[open]** Needs the owner's answer
2. What is the "expanded desktop environment": a normal resizable
   window, or a full-screen layer over the desktop? (It now only
   manages/launches actions, so a normal window is the cheap default.)
3. Minimum macOS version. **[my call]** macOS 15+ (new Mac, newest APIs).
4. Public or private repo, and a license. **[my call]** private, no
   license yet.

## 8. Machine setup (after the Mac reset)

1. Install Xcode from the App Store; open once and accept the license.
2. `xcode-select --install` (command line tools).
3. Install Homebrew, then `brew install gh git`; `gh auth login`.
4. `gh repo clone NachikethReddyY/Ultra-Mac`
5. When the code exists: `./scripts/build.sh && open build/UltraMac.app`

(Swift toolchain ships with Xcode. No other dependencies planned.)

## 9. Milestones

- M0 design (this doc) -> review
- M1 shell **built, unverified on screen**. Status item, panel,
  expand-to-window, global hotkeys and overlays are implemented. Hello is
  a placeholder module. Poke exercises the hotkeys and overlays.
- M2 module system **built, unverified on screen**. Module enablement and
  Poke settings persist. Launch at login is planned.
- M3 first real actions: wallpaper switcher, clipboard drying rack,
  Pokey (owner to describe when we reach it)
- M5 signing, notarization, DMG/Homebrew (needs Apple Developer account)
