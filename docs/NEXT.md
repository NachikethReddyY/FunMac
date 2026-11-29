# Next steps (written just before the Mac reset, 2026-11-29)

Everything built so far is on `main`. This file records what was asked
for but **not done yet**, plus findings, so work can resume on a fresh Mac.

## Built since the first notes (all merged to main, none heard or seen on screen yet)

- **Call audio:** tap sound now plays through `AVAudioPlayer` (12-player pool)
  as normal app audio. Check it in a real call with system audio shared.
- **Sound options:** five macOS sounds, a synthesized knock, custom file
  import (10 MB / 10 s cap), preview, volume, mute.
- **Menu bar controls:** panel has a Poke section (Poke switch, Presentation
  Mode switch, Sound switch, volume slider, hotkey hints, status line).
- **Launch at login:** Settings toggle using `SMAppService.mainApp`
  (off by default). Poke itself still starts OFF at every launch.
- **Presentation Mode hotkey:** works even when Poke is off, asks for
  Accessibility, shows an on-screen message on failure, and only starts the
  click tap after the badge and exit hotkey are in place. Still untested
  against a real event tap. `CODESIGN_IDENTITY` env var in build.sh lets a
  stable identity keep the Accessibility grant across rebuilds.

## Still to verify on a real Mac

- Presentation Mode: grant Accessibility, press control+option+T in Keynote,
  confirm clicks only tap, keyboard works, menu bar clickable, hotkey exits.
- Sound in a Zoom/Meet/Loom screen share.
- Panel layout (320x500), Settings > Startup, login item approval flow.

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
