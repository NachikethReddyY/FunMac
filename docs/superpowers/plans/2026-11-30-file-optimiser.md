# Ultra Mac: file optimiser module (rewrite 2)

Status: plan. Decisions are listed in section 9 and need answers before code.
Supersedes the first version of this file.

Sources: a full read of Clop (`FuzzyIdeas/Clop`, commit `94cdc51`, Oct 2026),
clean-room only. Clop is GPL-3.0; its code is not copied, only its behaviour
and architecture are used as reference.

## 1. What this is

Ultra Mac is the hub app (renamed from FunMac, see section 4). The file
optimiser is one module in it. It watches folders you choose and optimises
what lands there, in the background:

- **Shrink** images (and later video and PDF) without visible loss.
- **Convert** formats (for example every screenshot to PNG, HEIC to JPEG).
- **Strip** metadata (GPS, camera info) when asked.
- **Filter** by type: a blacklist (never touch these) or a whitelist (only
  touch these), plus size bounds and ignore-file patterns.
- **Automate** per folder: an ordered list of steps, each with an optional
  filter, run on every new file.

Default behaviour: replace in place, no backup folder. Originals are not
kept unless an automation asks for it (section 6).

## 2. What Clop does, and what we take from it

Verified in the source. File paths are in the Clop repo.

| Concern | Clop implementation | What Ultra Mac takes |
| --- | --- | --- |
| Folder watch | `Clop/FileOptimisationWatcher.swift`, FSEvents via `LowtechFSEvents`, latency 0.3 s | `FSEventStream` directly. No dependency. |
| Ignore file | `.clopignore-<type>` in the watched folder, matched with the `swift-ignore` package | A gitignore-style file. Matching is our own code. |
| Type blacklist | `Settings.swift`: `imageFormatsToSkip` (default: TIFF), `videoFormatsToSkip` (default: MKV, M4V), `audioFormatsToSkip` | Blacklist, plus a whitelist mode on top. |
| Size bounds | `maxImageSizeMB` 50, `maxVideoSizeMB` 500, `maxPDFSizeMB` 100; `minImageSizeKB` 50, `minVideoSizeKB` 200 | Per-type min and max, on by default with the same starting values. |
| Flood guard | `maxImageFileCount` 4, `maxVideoFileCount` 1, `maxPDFFileCount` 2; over the limit, the batch is cancelled and a notice is shown | Same idea: a per-folder cap per burst. Over it, stop and ask. |
| First-launch guard | `withinSafeMeasureTime`: the first 30 s after first launch, more than 5 events disables the watcher | Do not process the existing backlog. Index it and offer "process now" with a count. |
| Settle before read | `waitForModificationDateToSettle` | Wait until size and mtime are stable before reading. |
| Own-write loop guard | `.ignoreSelf`/`.markSelf` FSEvents flags, `alreadyOptimisedFiles` set | Record each path we wrote, ignore its event for a short TTL, and mark outputs with an xattr (below). |
| Processed marker | xattr `clop.optimisation.status` (`ClopUtils.swift:317`) | Xattr `com.ultramac.optimised` with a version, so we never re-encode our own output. |
| Batch mode | `useBatchModeForFolders` on, threshold 30 files, a native table window | Later (M5). |
| Pipeline model | `Pipeline.swift`, `PipelineStep.swift`: steps with `if`/`ifNot` filters, `FilterCondition` (types, regex, name, size, width, height, DPI, copiedBy) | The filter set, reused. Steps as typed data, not text. |
| Text DSL | `PipelineTextView.swift`, `parsePipelineStep`, autocomplete | **Not taken.** A form UI covers the same jobs with less code. |
| Output naming | `FileNameTemplate.swift`: `%f` name, `%e` ext, `%P` path, `%y %m %d %H %M %S`, `%r` random, `%i` counter | Same tokens for output names. |
| Backups | `BatchBackup.swift`: APFS `clonefile` before any batch, manifest, kept until restore or explicit delete | Off by default. See the backup note below. |
| Engines | Binaries in `Clop/bin/`, packed as `bin.tar.lrz` with a SHA-256, codesigned, found via `BIN_DIR` | See section 7. Not copied as-is. |
| Remote control | `ClopCLI/MCP*.swift`: 25+ tools (`clop_optimise`, `clop_pipeline_*`, `clop_settings_*`) | Later. Our rules are data, so an MCP or CLI layer is cheap to add. |

**Backup note, checked in the code.** Clop's backup uses APFS `clonefile`,
which costs almost nothing while the original is untouched. An in-place
optimise rewrites the file, so the clone then holds the full old blocks. For
a rewritten file the backup costs the full original size, the same as a copy.
Keeping backups therefore roughly doubles the space used by everything that
has been optimised. This is why the default is off.

## 3. Architecture

Fits FunMac's existing module contract (`Sources/UltraMacCore/Module/FunModule.swift`)
and its `Services` layer. The module is called `optimiser`.

```
Sources/UltraMacCore/Optimiser/
  OptimiserModule.swift       FunModule conformance; start/stop; panel and settings views
  Watch/
    FolderWatcher.swift       FSEventStream per enabled folder, latency 0.3 s
    SettleGate.swift          waits for size and mtime to be stable
    OwnWriteGuard.swift       ignores events for paths we just wrote (TTL)
  Rules/
    FolderRule.swift          folder, type mode (blacklist | whitelist), size bounds, ignore globs, automations
    Automation.swift          ordered steps, optional filter, output template
    FilterCondition.swift     filter fields (types, name, size, dimensions)
    IgnoreFile.swift          .ultramac-ignore parser (gitignore-style)
    RuleMatcher.swift         pure function: file facts -> handle | skip(reason) | needs-confirmation
  Pipeline/
    Step.swift                enum: convert, optimise, downscale, stripMetadata, rename, move, delete
    Pipeline.swift            runs steps on a temp file, then atomically replaces or writes output
    Engine.swift              protocol every engine implements (section 7)
    AppleImageEngine.swift    ImageIO / CoreGraphics (M1)
    AppleVideoEngine.swift    AVFoundation, HEVC (M4)
    AppleDocumentEngine.swift PDFKit (M4, limited)
  Queue/
    JobQueue.swift            serial by default; concurrency cap; pause; cancel; flood guard
    JobLog.swift              ring buffer of recent results for the panel: saved, skipped (with reason), failed
  Store/
    RuleStore.swift           Codable rules, stored like the existing settings (UserDefaults)
```

Rules that the code must follow:

1. **Main actor stays light.** Decode, encode, and file I/O run in an actor
   off the main thread. The UI only reads `JobLog` snapshots.
2. **Matcher is pure.** `RuleMatcher` takes facts (path, UTType, size,
   pixel size, existing ignore patterns) and returns a decision. No I/O.
   This makes it fully unit-testable.
3. **Write to temp, then replace.** Every step writes beside the target and
   replaces it only after success. A crash never leaves a half-written file.
   The temp file is created in the same folder so the replace is an atomic rename.
4. **Never grow a file silently.** If an optimise result is larger than the
   input, discard it and log "kept original, result was larger". Clop does
   the same (`allowLarger: false` by default).

## 4. Rename: FunMac to Ultra Mac (done locally)

Done in the working tree. Not committed, and nothing was pushed.

- Display name: **Ultra Mac**. Identifiers: **UltraMac** (`UltraMacCore`,
  `UltraMacCoreTests`, executable `UltraMac`, `UltraMac.app`).
- Directories moved with `git mv`: `Sources/UltraMac`, `Sources/UltraMacCore`,
  `Tests/UltraMacCoreTests`.
- **Kept on purpose:**
  - `FunMac.icon` and `FunMac-Dev.icon`: icon stays for now, as you asked.
  - The signing identity `FunMac Local Signing` in the keychain. Renaming it
    would make every build ad-hoc signed and reset permissions.
  - Saved-data paths: `~/Library/Logs/FunMac`, `Application Support/FunMac/`.
  - Saved-settings keys: `funmac.*` in UserDefaults. Renaming would reset
    settings like Poke, hotkeys and the clipboard list.
  - Bundle ID `com.funmac.app`. Changing it resets every macOS permission grant.
- Verified: `swift build` passes and `swift test` passes (475 tests, 48 suites).
- Dated plan files under `docs/superpowers/plans/` keep their old names. They are history.

Still open (section 9): the GitHub repository name, the local folder name,
and the bundle ID.

## 5. The core rule model

```swift
struct FolderRule: Codable, Identifiable {
    var id: UUID
    var folder: String                    // stored portable (~/…)
    var enabled: Bool
    var typeMode: TypeMode                // .blacklist([UTType]) | .whitelist([UTType])
    var minBytes: Int64?
    var maxBytes: Int64?
    var ignoreGlobs: [String]             // also read from .ultramac-ignore in the folder
    var maxFilesPerBurst: Int             // flood guard, default 5 (images)
    var processExistingOnEnable: Bool     // default false
    var automations: [Automation]         // ordered
}

struct Automation: Codable, Identifiable {
    var id: UUID
    var name: String                      // "Screenshots to PNG"
    var filter: FilterCondition?          // optional, per automation
    var steps: [Step]
    var output: Output                    // .replaceInPlace | .sameFolder(template) | .subfolder(name)
    var keepOriginal: KeepOriginal        // .none (default) | .trash | .backupFolder
}
```

Worked examples, as they would appear in the form UI:

- **Screenshots to PNG.** Folder `~/Desktop/Screenshots`. Whitelist `[heic, jpeg, tiff]`.
  Step `convert(png)`. Output replace in place. Keep original: none.
- **Shrink big downloads.** Folder `~/Downloads`. Type image. Min 5 MB.
  Step `optimise(balanced)`. Output replace in place.
- **Skip RAW.** Folder `~/Pictures/Import`. Blacklist `[raw, dng]`.
- **Strip location.** Folder `~/Pictures/Share`. Step `stripMetadata`.

## 6. Backups and originals (new default)

| Mode | What happens to the original | Extra storage | Use when |
| --- | --- | --- | --- |
| **None (default)** | Replaced by the result | 0 | Screenshots, downloads: you accept the result |
| Trash | Moved to Trash, then the result is written | Full original size until Trash is emptied | You want a safety net for a few days |
| Backup folder | Copied to `Application Support/UltraMac/Backups`, kept | Full original size, indefinitely | Rare: only for folders where losing a source is unacceptable |

Trash is the only option that needs no custom restore UI, because Finder
handles it. It is still double storage until emptied. The default needs
no backup at all.

## 7. Engines

The engine is the thing that actually shrinks or converts a file. Choosing
it is the biggest decision.

### 7.1 Options

| Option | How it works | Pros | Cons |
| --- | --- | --- | --- |
| **A. Apple frameworks only** | ImageIO, CoreGraphics, AVFoundation (HEVC via VideoToolbox), PDFKit | No bundled binaries. Apple licence. Hardware HEVC encode. Small app. Simple signing and notarisation. | PNG cannot be palette-quantised, so screenshots shrink much less than with pngquant. GIF optimisation is weak. PDF image downsampling is not possible without Ghostscript. Some formats depend on macOS version. |
| **B. Bundle Clop-style engines** | Ship pngquant, jpegoptim, gifsicle, ffmpeg, Ghostscript, gifski, libvips, exiftool inside the app | Best compression per file. Proven settings. | Several engines are GPL or AGPL, which changes how the app can be licensed and distributed (section 7.3). Large app. Each binary needs codesigning, notarising and updates. Maintenance burden. |
| **C. Use what the user installed** | Detect Homebrew tools (`/opt/homebrew/bin`, `/usr/local/bin`) and use them if present, else fall back | No licence exposure from us. App stays small. Best quality when the user has the tools. | The user must install Homebrew and the tools. Output differs between Macs. Harder to support. |
| **D. Hybrid, recommended** | One `Engine` protocol. Apple engines always present. External engines (C) are optional adapters, detected at runtime. Nothing GPL is bundled. | Works out of the box, gets better when tools exist. Licence is clean because we never ship GPL code. Adding an engine later is one adapter. | Two code paths to test. Results vary by machine, so the UI must show which engine ran. |

### 7.2 Recommendation

**D, built in stages.** M1 ships option A only, behind the `Engine`
protocol. M3 adds option C adapters, starting with pngquant (the biggest
PNG win) and jpegoptim. Option B is not taken unless you decide to make Ultra Mac
GPL. Ghostscript and gifski are AGPL, the strictest of these, so they are
the last to consider even as optional adapters.

### 7.3 Licences (from memory, verify before shipping)

| Tool | Licence | Matters for |
| --- | --- | --- |
| pngquant | GPL-3.0, commercial licence available | Bundling would make the app GPL |
| jpegoptim | GPL-2.0-or-later | Bundling |
| gifsicle | GPL-2.0 | Bundling |
| ffmpeg | LGPL-2.1+; GPL if built with libx264 or libx265 | Bundling depends on the build |
| libvips | LGPL-2.1+ | Bundling is easier (LGPL) |
| gifski | AGPL-3.0 | Strictest; avoid bundling |
| Ghostscript | AGPL-3.0, commercial licence available | Strictest; avoid bundling |
| exiftool | Artistic / GPL | Bundling |
| cwebp (libwebp) | BSD-3-Clause | Easiest |

Running a tool that the user installed separately (option C) does not make
our app GPL. Shipping the binary inside our app does.

### 7.4 Apple engine: what it can and cannot do

- **JPEG**: ImageIO re-encode at a chosen quality. Good.
- **PNG**: lossless re-encode only. Little saving. Palette quantisation
  (the big win for screenshots) needs pngquant or our own quantiser.
- **HEIC / HEIF**: read and write via ImageIO. Good.
- **GIF**: read; animated write is possible. Optimisation is weak.
- **Video**: AVAssetExportSession presets and VideoToolbox HEVC. Good, and
  uses the media engine on Apple silicon.
- **PDF**: PDFKit can strip and rewrite. It cannot downsample embedded images.
  Real PDF shrinking needs Ghostscript.
- **Downscale**: CoreGraphics or ImageIO thumbnail API. Good.

## 8. Milestones

**M0. Spike (half a day).** One folder, FSEventStream, prints events. Check
TCC prompts on Desktop, Downloads and Documents, and check the own-write
guard by writing a file from inside the watched folder.

**M1. Images, Apple engine, one folder, no UI.** `FolderWatcher`, `SettleGate`,
`OwnWriteGuard`, `AppleImageEngine` (convert, optimise, downscale, strip).
Hard-coded rule. Tests: `RuleMatcher`, `IgnoreFile`, `Pipeline` (atomic
replace, failure leaves the original alone, larger result is discarded),
`SettleGate` (growing file handled once), `OwnWriteGuard`.

**M2. Rules and panel UI.** `RuleStore`, blacklist and whitelist editor, size
bounds, `.ultramac-ignore`, job log in the panel, pause switch, flood guard,
backlog prompt on enable.

**M3. Automations and external engines.** Ordered steps with per-step
filters, output templates, keep-original option (Trash or backup folder),
and the first external adapter (pngquant, detected at runtime, section 7).

**M4. Video and PDF.** AVFoundation HEVC presets for video. PDFKit for light
PDF work. Ghostscript only if you decide on it.

**M5. Polish.** Batch window for large drops, savings summary in the panel
("saved 2.3 GB this month"), presets ("Screenshots", "Downloads cleanup",
"Camera import"), and optionally an MCP or CLI layer like Clop's.

Not in v1: a text DSL, third-party plugins (FunMac's non-goal stays), an
account, or a store listing.

## 9. Decisions you need to make

Each has a recommendation. The full comparison is in the HTML presentation.

1. **Engines.** Recommended: **D, hybrid**, starting with Apple-only (option A). Alternatives: A only, or B (bundle, makes Ultra Mac GPL).
2. **Framework.** Recommended: **a small engine framework**: a `Step` enum, an `Engine` protocol, a job queue, and a pure rule matcher. No text DSL, no plugin loading. Alternative: per-feature code with no shared layer (faster for one feature, slower once there are three).
3. **Backups.** Recommended: **off by default**, with a per-automation choice of Trash. Alternative: backup folder by default (costs full storage).
4. **Bundle ID.** Recommended: **keep `com.funmac.app`** until a public release, so permissions survive. Alternative: `com.ultramac.app` now, and re-grant permissions once.
5. **GitHub repo name.** Renaming on GitHub is outward-facing, so I have not done it. Your call.
6. **Local folder name.** `~/Developer/FunMac` can stay or become `UltraMac`. Not required for the app to work.
7. **Saved keys.** Recommended: **keep `funmac.*` keys and paths** so settings survive. Alternative: rename them and reset settings.
8. **Default lossiness.** Recommended: **lossless or near-lossless** by default, with a "smaller" toggle per automation. Alternative: lossy by default (smaller files, visible loss on photos).
9. **Scope of M1.** Recommended: **images only**. Alternative: images and video together.

## 10. Next step

Answer section 9. Then M0 starts on a branch, `t3/ultramac-optimiser`, and
does not touch the existing modules. The rename stays uncommitted until you
say to commit it.
