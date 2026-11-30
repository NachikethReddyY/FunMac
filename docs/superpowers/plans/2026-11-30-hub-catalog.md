# FunMac Hub: Library, Install, Trigger, Per-Feature Settings

> **For agentic workers:** Implement task-by-task. Checkbox (`- [ ]`) steps track progress. Pure logic first (`swift test`), then UI.

**Goal:** Turn FunMac into a hub. It lives in the menu bar. The optional window lets you:
1. **Browse a Library** of available features and **install / remove** them.
2. **Trigger** any installed feature's actions from the panel or window.
3. **Configure** each installed feature on its own settings page (enable, shortcuts, its own options).

**Reading of the request:** "Extensions" means features the hub can add and remove. v1 uses a catalog compiled into the app, which matches DESIGN.md (modules are compiled in; third-party plugins are a non-goal). External extensions are an open decision, see the end.

## What exists today (`main`)

- `FunModule` protocol: `id`, `name`, `symbol`, `actions: [FunAction]` (with `defaultShortcut`), optional `settingsView`, `enabledByDefault`, `start/stop`.
- `ModuleRegistry`: register, enable/disable, enabled IDs in `funmac.enabledModules`.
- `LauncherView` (320x500 panel): a tile grid, each with an enable switch. Poke controls sit above the grid.
- `ExpandedView`: sidebar of **enabled** modules plus Settings. Each module shows its `settingsView` or a placeholder.
- `SettingsView`: module on/off list, Launch at login, Quit.

Gaps: no install vs. enable split; no catalog; actions are not listed or runnable from the UI; no shortcut editing; no per-module page with a standard layout; no removal of a module's data.

## Model

- **Available** (catalog): every feature compiled in. Metadata: `id`, `name`, `symbol`, `summary`, factory.
- **Installed**: a feature in the hub. Stored as IDs in `funmac.installedModules`. Installing does not start it.
- **Enabled**: an installed feature that is running (hotkeys, overlays, monitors). Stored as today in `funmac.enabledModules`. Enable is only allowed when installed.
- **Remove**: stops the feature, unregisters its hotkeys, removes it from installed/enabled. Its settings are kept under its own key prefix, so reinstalling restores them (DESIGN.md). A "Delete its data" action clears them.
- **Trigger**: each `FunAction` can be run from the panel, the window, or its shortcut. Running does not require the feature to be enabled only if the action is marked `runsWhenDisabled` (default false).

## Decisions (my calls; change before Phase 2)

| # | Decision | Default |
|---|---|---|
| D1 | Catalog source | Compiled-in list (`ModuleCatalog.all`). No downloads. |
| D2 | Installed by default | Poke and Hello stay installed and enabled, so an upgrade changes nothing. |
| D3 | Install vs enable | Separate. Install adds to the hub; enable starts it. |
| D4 | Settings storage | Each module namespaces its keys as `funmac.<id>.*`. Remove keeps them unless "Delete its data". |
| D5 | Shortcut editing | A recorder per action. Conflicts use `HotkeyRegistry` and show the owner's name. |
| D6 | Panel | Installed tiles with an enable switch, plus a row of Run buttons per action (compact). |
| D7 | Window sidebar | **Library**, **Installed** (one row per feature, with its page), **Settings** (global). |

## File Structure

```
Sources/FunMacCore/Module/
  ModuleCatalog.swift          available features: id, name, symbol, summary, factory
  ModuleRegistry.swift         + install/remove, installed IDs, data-clear hook
  FunModule.swift              + summary, runsWhenDisabled on FunAction
Sources/FunMacCore/Hub/
  HubModel.swift               @Observable: library rows, installed rows, install/remove/enable/run
  ShortcutStore.swift          pure: user overrides for FunAction shortcuts, persisted
Sources/FunMacCore/UI/
  LibraryView.swift            catalog list with Install / Remove
  ModuleDetailView.swift       standard page: header, enable switch, actions + shortcut recorder, module settingsView, remove
  ShortcutRecorderView.swift   records a KeyCombo, shows conflicts
  LauncherView.swift           panel: installed tiles + compact Run row
  ExpandedView (same file)     sidebar: Library, Installed, Settings
Tests/FunMacCoreTests/
  ModuleCatalogTests.swift, ModuleRegistryInstallTests.swift,
  ShortcutStoreTests.swift, HubModelTests.swift
```

## Phase 1: Model (pure, tested)

- [ ] **1.1 Catalog.** `ModuleCatalog` lists Hello, Poke. Test: IDs unique; every entry builds a module.
- [ ] **1.2 Install state.** `ModuleRegistry` gains `installedIDs`, `install(id)`, `remove(id)`. Remove stops the module and unregisters its hotkeys. Enable requires installed. Stored in `funmac.installedModules`; migration: existing users get all currently enabled modules installed. Tests: install does not start; remove stops; re-install restores settings; enable without install is a no-op; migration.
- [ ] **1.3 Shortcut overrides.** `ShortcutStore` maps `actionID` to `KeyCombo?` (`nil` = unbound, absent = default). Test: default, override, cleared, round trip, reset to default.
- [ ] **1.4 Hub model.** `HubModel` builds rows: library (available, installed flag), installed (enabled flag, actions with effective shortcut, conflicts). Commands: install, remove, enable, run(action), setShortcut. Test with a fake registry/hotkey service.

## Phase 2: Hotkeys follow the model

- [ ] **2.1** When a shortcut changes, unregister the old token and register the new one. On conflict, keep the old one and report the owner's name.
- [ ] **2.2** Remove and disable release every token the feature owns. Test with the fake `HotkeyServing`.

## Phase 3: UI

- [ ] **3.1 Panel.** Tiles for installed features only. Each tile: enable switch, and a long-press or small menu of its actions (Run). Keep 320x500. Empty state: "Add features in Library".
- [ ] **3.2 Library.** List of available features: symbol, name, summary, **Install** or **Remove**. Note for Poke: "needs Accessibility for Presentation Mode".
- [ ] **3.3 Installed + detail.** Sidebar row per installed feature. Detail page:
  - header with symbol, name, summary;
  - enable switch;
  - **Actions**: each with Run and a shortcut recorder (Reset);
  - the module's own settings (`settingsView`);
  - **Remove** and **Delete its data**.
- [ ] **3.4 Global Settings.** Keep launch at login and Quit. Module on/off list moves into Library/detail.
- [ ] **3.5 Shortcut recorder.** Captures modifiers plus a key, rejects bare keys, shows conflicts, Esc cancels.

## Phase 4: Verify on a Mac

- [ ] `swift test` passes.
- [ ] Remove Poke: its tile, hotkeys and cursor overlay go away; reinstall brings its settings back.
- [ ] Change a shortcut: the new one works, the old one does not. A conflicting shortcut is refused with the owner named.
- [ ] Run an action from the panel and from the window.
- [ ] Upgrade from the current build: enabled modules stay enabled and installed.

## Open question: what "extensions" should mean

1. **Built-in catalog only** (this plan). Safe and fast. Adds features only through app updates.
2. **Declarative extensions**: a JSON manifest, installed from a file or URL, that adds actions such as run a shell command, open a URL, or press a shortcut. No code loads, so it is safe. Needs a manifest schema and a confirmation step before running commands. *(Recommended as phase 2.)*
3. **Third-party code plugins**: loadable bundles or scripts. Needs signing, a sandbox, and a review model. Large, and against the current non-goals in DESIGN.md.

Recommendation: build 1 now, design the module contract so 2 fits later.

## Status

Done in this pass (`swift test`: 158 tests in 10 suites pass; `./scripts/build.sh` builds `build/FunMac.app`, ad-hoc signed):

- **Poke hotkey conflict.** `FunAction.ownsHotkey` marks actions whose module registers its own combo. Poke's two actions set it. The hub never registers or rebinds them, so Poke keeps ⌃⌥P / ⌃⌥T and no false conflict appears. Tests: `HubModelTests` (owned hotkey, Poke registered once).
- **Phase 3.1 Panel.** Installed features only, each with its enable switch and a Run menu. Empty state "Add features in Library". Still 320x500.
- **Phase 3.2 Library.** Catalog list with Install / Remove through `HubModel`. Poke's summary carries "Needs Accessibility for Presentation Mode".
- **Phase 3.3 Installed detail.** Sidebar row per installed feature. The page has the header, enable switch, Actions (Run, shortcut recorder, Clear, Reset), the module's own settings, Remove, and Delete its data (confirmed with an alert; it removes the feature and erases its `funmac.<id>.` keys and shortcut overrides).
- **Phase 3.4 Settings.** Launch at login and Quit only.
- **Phase 3.5 Shortcut recorder.** Pure `ShortcutCapture` maps key presses to `KeyCombo`, rejects bare keys, and treats Esc as cancel. Tests: `ShortcutCaptureTests`. Conflicts show "In use by <owner>".
- **Wiring.** One `HotkeyService` is shared by the registry and the hub. Every catalog feature is registered at launch so the Library can install it.

Not done or not verified:

- Phase 4 (on-Mac checks) is not run. The app was not launched, per the task rules, so the panel, sidebar and recorder are compiled but not seen on screen.
- Migration gap: `ModuleRegistry` migration installs only `enabledByDefault` catalog entries, so Hello is not installed on upgrade. Decision D2 says Hello should stay installed. Left unchanged because Phase 1 is already verified.

### UI pass

- **Features.** The sidebar item "Library" is now "Features", with the page title and the panel empty state "Get features in Features". The page is a card grid: symbol, name, summary, Installed / Not installed, and Install or Open. Open goes to the feature's page.
- **Feature page.** The header has the large symbol, name, summary, the Enabled switch and Remove. Sections: Shortcuts (Run and the recorder; Poke's shortcuts are read-only), Settings (the module's own view, embedded as-is in a titled section), and Danger zone (Remove, and Delete its data with confirmation). Remove and Delete return to Features.
- **Keyboard.** A top-level Keyboard page holds the Hyper Key picker, Include Shift, Replace with ✦, the hints and Restore original keys. The Keyboard section moved out of Settings; Settings keeps a link to the new page.
- **Sidebar rule.** `SidebarItem.resolved` picks the page to show. A missing selection or a removed feature falls back to Features. Tests: `SidebarSelectionTests`.
- **Checks.** `swift test`: 229 tests in 11 suites pass. `./scripts/build.sh` builds, and `codesign --verify` passes. The app was not launched, so the layout has not been seen on screen.

### Logic pass

- Hello is removed: `HelloModule`, its catalog entry and its tests. The registry ignores stored IDs that are neither in the catalog nor registered, so a leftover `hello` entry in `funmac.installedModules` does nothing. This replaces decision D2 (keep Hello installed on upgrade).
- Categories: `ModuleCategory` (Keyboard, Pointer, Fun) on each catalog entry and on `FunModule` (default Fun). `ModuleCatalog.grouped(matching:)` filters by name or summary and returns non-empty groups in category order. Poke is Pointer; Hyper Key is Keyboard.
- Catalog factories take a `ModuleEnvironment` (cursor hider, Hyper Key service), so each module gets only the services it uses.

### Window pass

- **Features page.** Search field (`.searchable`, filters through `ModuleCatalog.grouped(matching:)`, shows "No features match"). Sections per category in enum order, only non-empty ones. Cards: tinted symbol, name, two-line summary, status capsule. Installed: Remove (destructive, confirmed with an alert, calls `HubModel.remove`) and Open. Not installed: Install. Open and Install are blue, prominent.
- **Sidebar.** Features at top; then one section per category with an installed feature (title = category title); Settings at the bottom. The Keyboard item and `KeyboardView` are gone. Hyper Key's settings are `HyperKeySettingsView` on its feature page, in `UI/HyperKeySettingsView.swift`.
- **Settings.** Startup (launch at login) and Quit only.
- **Window.** Full-size content view, transparent title bar, hidden title. The sidebar's list has a 28 pt top content margin so the first item clears the traffic lights. Not seen on screen (app not launched).
- **Checks.** `swift build` passes. `swift test`: 266 tests in 11 suites pass, run with `DEVELOPER_DIR` set to Xcode.app because the Command Line Tools toolchain failed on the TestingMacros plugin, even after three `swift package clean` runs. `./scripts/build.sh` builds, and `codesign --verify` passes.
