# Ultra Mac

One menu bar icon that is a hub for lots of small, fun Mac mini-apps.
Click the icon for a menu of their commands; **Open Ultra Mac** shows the
window where you set them up, and **Settings…** (⌘,) holds login, menu bar
and permission settings. Install only the features you want. The interface
follows Apple's [Human Interface Guidelines](docs/INTERFACE.md).

## Build and run

On macOS 15 or later with the Swift toolchain, run:

```sh
./scripts/build.sh
open build/UltraMac.app
```

For repeat builds that should keep the macOS Accessibility grant, set
`CODESIGN_IDENTITY` to a stable signing identity (for example, a local
signing certificate). The default ad-hoc identity (`-`) changes the app's
code identity across rebuilds, so macOS may require granting Accessibility
again.

Install and enable **Dictation** from **Features** to type by voice: hold
**fn/🌐**, speak, and let go, or press it twice to talk hands-free. Speech is recognised on the Mac (Parakeet or Apple
speech), cleaned up by Apple Intelligence, and styled per app. Dictation's
Overview lists anything still to set up; set **Press 🌐 key to → Do
Nothing** in Keyboard settings. See [docs/DICTATION.md](docs/DICTATION.md).

Turn on Poke from the menu bar's **Features** menu. Press **⌃⌥P** to toggle
the pointer overlay or **⌃⌥T** to toggle Presentation Mode. To change Poke
settings, open Ultra Mac and select Poke in the sidebar.

Install and enable **Wallpaper** from **Features** to browse installed macOS
still images and import your own. Choose Fill, Fit, or Span across connected
displays, and use the slideshow or assign shortcuts for the next and previous
wallpapers. Install and enable **Lid Fold** from **Features** to animate the
built-in screen on a MacBook with a supported lid-angle sensor. Lid Fold keeps
the fold at the current angle and reverses it when the lid opens. Set your
normal viewing angle on the Lid Fold page.

## Permissions

| Feature | macOS permission |
| --- | --- |
| Dictation | Microphone, Accessibility |
| Poke | None |
| Presentation Mode | Accessibility |
| Lid Fold | Screen Recording |

Nothing is asked for at launch. **Settings → Permissions** shows each one
and asks when you press its button.

To use Presentation Mode, allow Ultra Mac in **System Settings → Privacy &
Security → Accessibility**. Share your entire screen instead of a single
window so viewers can see the pointer overlay.

## Status

The menu bar shell, module enablement, Poke settings, pointer overlay,
tap sound and Presentation Mode are built. On-screen appearance, live
hotkeys, event capture, audio and screen sharing still need manual
verification. Launch at login is planned. See [docs/DESIGN.md](docs/DESIGN.md).
