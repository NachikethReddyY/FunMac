# FunMac

One menu bar icon that is a hub for lots of small, fun Mac mini-apps.
Click the icon for a quick panel; expand it into a full desktop-style
window where the mini-apps live. Install only the ones you want.

## Build and run

On macOS 15 or later with the Swift toolchain, run:

```sh
./scripts/build.sh
open build/FunMac.app
```

For repeat builds that should keep the macOS Accessibility grant, set
`CODESIGN_IDENTITY` to a stable signing identity (for example, a local
signing certificate). The default ad-hoc identity (`-`) changes the app's
code identity across rebuilds, so macOS may require granting Accessibility
again.

Enable Poke in the menu bar panel. Press **⌃⌥P** to toggle the pointer
overlay or **⌃⌥T** to toggle Presentation Mode. To change Poke settings,
expand the panel and select Poke in the sidebar.

## Permissions

| Feature | macOS permission |
| --- | --- |
| Poke | None |
| Presentation Mode | Accessibility |

To use Presentation Mode, allow FunMac in **System Settings → Privacy &
Security → Accessibility**. Share your entire screen instead of a single
window so viewers can see the pointer overlay.

## Status

The menu bar shell, module enablement, Poke settings, pointer overlay,
tap sound and Presentation Mode are built. On-screen appearance, live
hotkeys, event capture, audio and screen sharing still need manual
verification. Launch at login is planned. See [docs/DESIGN.md](docs/DESIGN.md).
