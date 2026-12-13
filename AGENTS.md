# AGENTS.md

Guidance for AI coding agents (and humans) working in **CleanThyMac**.

## What this repository is

CleanThyMac is a native macOS disk-cleanup utility written in Swift 6 with SwiftUI and AppKit.
It scans for hidden storage bloat, shows the user exactly what it found, and only cleans items
after an explicit **Scan → Present → Approve → Apply** flow.

The app is a Swift Package Manager project with **zero third-party dependencies**:

- `CleanThyMacCore` — testable engine (models, safety policy, scanners, APFS sizing, cleanup, audit).
- `CleanThyMac` — SwiftUI/AppKit executable, packaged into `dist/CleanThyMac.app`.
- `CleanThyMacTests` — Swift Testing suite.

## Golden rules

1. **Never weaken a safety invariant.** See [Safety invariants](#safety-invariants). If a change
   requires touching `SafetyPolicy`, the default answer is no; add a test and a written rationale first.
2. **Nothing is deleted without explicit approval.** Scanning is read-only. New item kinds default
   to unselected unless they are unambiguously safe, regenerable, and not in use.
3. **Trash is the default.** `DeletionMode.moveToTrash` must stay the default; permanent deletion
   stays behind an explicit opt-in and confirmation.
4. **Keep it native and offline.** No Electron, WebView, localhost server, analytics, crash reporting,
   network calls, or new package dependencies. The only frameworks should be Apple's.
5. **The core stays testable.** Put logic in `CleanThyMacCore`, not in views. Inject file-system
   roots, app inventory, snapshot deletion, and audit paths through the existing protocols.
6. **Every safety or scanner change needs a test.** Use temporary directories; never test against
   the real home directory.
7. **Do not commit build output.** `.build/`, `dist/`, `.swiftpm/`, and `.DS_Store` are ignored.
   Screenshots in `docs/assets/` are the one intentional exception.

## Commands

```bash
# Run the full test suite (works with Command Line Tools; applies the CLT shim if needed)
./scripts/test.sh

# Build, icon-generate, package, strip, and ad-hoc sign dist/CleanThyMac.app
./scripts/build_app.sh

# Launch the built app
open dist/CleanThyMac.app

# Verify the bundle
file dist/CleanThyMac.app/Contents/MacOS/CleanThyMac
otool -L dist/CleanThyMac.app/Contents/MacOS/CleanThyMac
codesign --verify --deep --strict --verbose=2 dist/CleanThyMac.app

# Regenerate README screenshots from the real UI using deterministic sample data
./dist/CleanThyMac.app/Contents/MacOS/CleanThyMac --render-screenshots "$PWD/docs/assets"
```

`swift test` and `swift build` work directly when a full Xcode toolchain is installed. On machines
with only Apple Command Line Tools, `scripts/test.sh` and `scripts/build_app.sh` automatically work
around a known duplicate `module.modulemap` packaging bug by pointing SwiftPM at a shim.

## Repository map

```text
Sources/CleanThyMacCore/
  Models/CleanupModels.swift          # ScanItem, RiskLevel, ScanReport, audit/lifetime models
  Safety/SafetyPolicy.swift           # Protected paths, parent-root guard, TOCTOU/symlink validation
  Safety/RunningAppInspector.swift    # Running + installed app inventory
  Utils/APFSSizer.swift               # fts_open physical block sizing; volume overview
  Scanners/ScannerProtocol.swift      # BloatScanner protocol, ScanContext, bounded concurrentMap
  Scanners/DeveloperToolchainScanner.swift
  Scanners/HiddenSystemHogsScanner.swift
  Scanners/BrowserAndAppCachesScanner.swift
  Scanners/StaleInstallersScanner.swift
  Scanners/ScanCoordinator.swift      # Concurrent TaskGroup orchestration + progress coalescing
  Execution/CleanupApplier.swift      # Re-validates, dry-runs, trashes/deletes, skips running apps
  Execution/PrivilegeRunner.swift     # Validated tmutil snapshot elevation
  Execution/AuditLogger.swift         # audit-log.json + lifetime-stats.json

Sources/CleanThyMac/
  CleanThyMacApp.swift                # @main App, NavigationSplitView, commands, screenshot hook
  ScreenshotRenderer.swift            # --render-screenshots sample-data PNG renderer
  ViewModels/CleanerViewModel.swift   # @Observable @MainActor state machine
  Views/                              # Sidebar, overview, category detail, approve sheet, history

Sources/CleanThyMacTests/CleanThyMacTests.swift
scripts/build_app.sh                  # Release build + .app packaging + codesign
scripts/test.sh                       # Swift Testing + CLT shim
scripts/generate_icon.swift           # 1024×1024 CoreGraphics app icon
Resources/Info.plist                  # Bundle metadata (min macOS 14.0)
docs/implementation_plan.md           # Design rationale and invariants
docs/walkthrough.md                   # Module-by-module implementation walkthrough
docs/assets/                          # README banner, app icon, rendered screenshots
```

## Safety invariants

These must remain true. They are enforced in `SafetyPolicy` and `CleanupApplier`:

- Protected system roots are never deletable: `/System`, `/usr`, `/bin`, `/sbin`, `/Library/Apple`,
  `/private/var/db`, `/private/var/vm`, `/Applications`.
- Protected user data is never deletable: `~/Documents`, `~/Desktop`, `~/Pictures`, `~/Movies`,
  `~/Music`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/Library/Keychains`, `~/Library/Messages`,
  `~/Library/Application Support/MobileSync`.
- Sensitive browser/app files are always rejected: cookies, `Login Data`, `Web Data`,
  `Local Storage`, `IndexedDB`, bookmarks, history, `chat.db`, `.keychain-db`.
- Parent roots (`~`, `~/Library`, `~/Library/Caches`, `~/Downloads`, ...) can never be deleted
  directly; only validated children inside an authorized scan root.
- Symlinks are never traversed (`FTS_PHYSICAL`) and are rejected both at scan time and again
  immediately before deletion (TOCTOU defense).
- `tmutil deletelocalsnapshots` tokens must match `^\d{4}-\d{2}-\d{2}-\d{6}$`.
- Running-app caches are flagged and skipped by default; admin elevation is requested only for
  explicitly approved Time Machine snapshot deletion.

## Coding conventions

- Swift 6 language mode; prefer `Sendable` value types and actors for shared state.
- UI state lives on `@MainActor`; `CleanerViewModel` is `@Observable`, not `ObservableObject`.
- Keep blocking filesystem work off the main thread; scanners are `async` and bounded
  (`ScannerHelpers.concurrentMap`, max 6 workers).
- Use `ByteFormat.string(_:)` for every user-visible byte count.
- Risk defaults are part of the product contract: `safe` may be pre-selected, `caution` and
  `reviewRequired` must not be.
- Match the existing style: no force-unwraps in new code, meaningful reasons in `rationale`,
  and tests that assert both the positive and the blocked case.
- Do not add dependencies to `Package.swift` without an explicit maintainer decision.

## Adding a scanner or cleanup target

1. Add the target detection to an existing scanner unless it is a genuinely new category.
2. Emit a `ScanItem` with a real `authorizedRoot` (the directory the scanner owns) and a
   user-facing `rationale` explaining why the item is safe or what is lost.
3. Choose the risk tier conservatively and set `isSelected` accordingly.
4. Add a test with a temporary directory proving detection, filtering, and default selection.
5. Run `./scripts/test.sh` and `./scripts/build_app.sh`.

## UI and screenshots

- Views consume `CleanerViewModel`; do not duplicate cleanup logic in views.
- Keyboard shortcuts are part of the UX: `⌘R` scan, `⌘↩` review/apply.
- README images are generated from the real views, not hand-drawn mockups. To refresh them,
  rebuild the app and run the `--render-screenshots` command above. The renderer injects fictional
  `/Users/demo` data and never scans the developer's disk.
- Keep the banner `docs/assets/banner.svg` lightweight and static; GitHub does not run scripts in SVG.

## Release checklist

1. `./scripts/test.sh` — all tests green.
2. `./scripts/build_app.sh` — bundle builds and `codesign --verify` passes.
3. Update `CFBundleShortVersionString` / `CFBundleVersion` in `Resources/Info.plist` when needed.
4. Refresh screenshots if UI changed.
5. Build the distribution zip:
   `ditto -c -k --keepParent dist/CleanThyMac.app CleanThyMac-macOS-arm64.zip`.
6. Tag `vX.Y.Z`, create the GitHub release, attach the zip, and update `README.md` if features changed.
