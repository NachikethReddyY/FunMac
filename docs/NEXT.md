# Next steps (written just before the Mac reset, 2026-11-29)

Everything built so far is on `main`. This file records what was asked
for but **not done yet**, plus findings, so work can resume on a fresh Mac.

## Requested, not built yet

1. **Tap sound must carry into calls.** `PokeSound` uses `NSSound` with
   the system "Pop" sound, which can be routed as an alert sound and may
   not be captured by "share system audio" in Zoom/Meet/Loom. Plan: play
   through `AVAudioPlayer` (a small pool, preloaded) so it is normal app
   audio. Verify in a real call with system audio shared.
2. **Sound options:** a few built-in tap sounds, plus importing a custom
   audio file (stored per user), plus mute and volume.
3. **Menu bar controls:** quick Poke on/off, Presentation Mode on/off,
   sound on/off and a volume slider reachable from the menu bar panel.
4. **Launch at login for the app** (`SMAppService.mainApp`), with a
   Settings toggle. **Poke itself must NOT start at login.** It should
   start off on every launch and only turn on via the hotkey (control +
   option + P) or the menu bar controls. Today the module's enabled state
   is persisted, so Poke can come back on at launch; change that.
5. **Presentation Mode hotkey (control + option + T) is reported not
   working.** Not yet diagnosed on a real machine. Leading hypotheses:
   - Accessibility permission: the app is signed ad hoc
     (`codesign --sign -`), so every rebuild changes its code identity and
     macOS drops the Accessibility grant. Fix: sign with a stable
     identity (an Apple Developer ID once Xcode and an account exist, or
     a local self-signed certificate) and re-grant once.
   - `togglePresentation()` silently returns early unless the engine is
     running and the Presentation hotkey token is registered; add visible
     feedback (an on-screen message) for every failure path.
   - Never exercised against a real event tap. Test with the exit hotkey
     ready, on a presentation app (Keynote/Slides).

## Also unverified on real hardware

- Presentation Mode click swallowing, menu bar pass-through, auto-off.
- Hand on a second monitor; Mission Control and system dialogs.
- Real real-cursor hiding after force-quit (recovery: `pkill FunMac`, or
  relaunch FunMac and Quit from the panel).

## After the reset

1. Install Xcode, open it once, accept the license.
2. `gh auth login`, then `gh repo clone NachikethReddyY/FunMac`.
3. `./scripts/build.sh && open build/FunMac.app`.
4. Tests: `swift test` (with Xcode no extra flags are needed).

## Later modules (separate plans, reuse the same shell)

- Wallpaper switcher
- Clipboard "drying rack"
