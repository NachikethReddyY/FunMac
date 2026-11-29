# FunMac

One menu bar icon that is a hub for lots of small, fun Mac mini-apps.
Click the icon for a quick panel; expand it into a full desktop-style
window where the mini-apps live. Install only the ones you want.

> Status: **design phase.** No code yet. See [docs/DESIGN.md](docs/DESIGN.md).

## Idea in one paragraph

Instead of shipping and maintaining many tiny Mac apps, FunMac is a
single host app. Each mini-app is a self-contained **module** that plugs
into the host, gets its own icon (SF Symbols), and can be turned on or
off. The host handles the menu bar item, the panel, the expanded window,
settings, and persistence.

## Roadmap

1. Design doc (this repo, now)
2. Bare-bones shell: menu bar icon, popover panel, expand to window
3. Module system with 2-3 sample modules
4. Settings, module on/off, launch at login
5. Real mini-apps, then desktop "decoration" modules

## Environment (rebuilding the Mac)

Everything lives in this repo so a fresh install can pick up from here.
See "Machine setup" in [docs/DESIGN.md](docs/DESIGN.md).
