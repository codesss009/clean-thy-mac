# CleanThyMac — Implementation Walkthrough

## Summary of What Was Built

**CleanThyMac** is a pure native macOS desktop application built with Swift 6, SwiftUI, AppKit, and Swift Charts, packaged as a standalone signed `.app` bundle (`dist/CleanThyMac.app`) with no localhost server or web runtime.

### Architecture & Key Files

1. **Core Models & APFS Sizing (`CleanThyMacCore`)**
   - [CleanupModels.swift](../Sources/CleanThyMacCore/Models/CleanupModels.swift): Defines `BloatCategory`, `RiskLevel` (`safe`, `caution`, `reviewRequired`), `ScanItem`, `DiskVolumeOverview`, `ScanReport`, `CleanupOutcome`, `AuditLogEntry`, `LifetimeImpactStats`, and lock-free `ByteFormat` (`ByteCountFormatStyle`).
   - [APFSSizer.swift](../Sources/CleanThyMacCore/Utils/APFSSizer.swift): Computes APFS physical block-allocated disk usage (`st_blocks * 512`) using Darwin `fts_open` / `fts_read` (`FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV`) with zero per-file Foundation object allocations and no symlink traversal, plus volume capacity inspection via `DiskVolumeInspector`.

2. **Safety & App-Conflict Guardrails**
   - [SafetyPolicy.swift](../Sources/CleanThyMacCore/Safety/SafetyPolicy.swift): Enforces an immutable protected-path denylist (`/System`, `/usr`, `/Applications`, `~/Documents`, `~/Desktop`, `~/Pictures`, `~/Movies`, `~/Music`, `~/.ssh`, `~/.gnupg`, `~/Library/Keychains`, `~/Library/Messages`, `MobileSync/Backup`), blocks sensitive browser files (`Cookies`, `Login Data`, `Bookmarks.plist`, `History.db`, `Local Storage`), prevents deleting parent roots (`~`, `~/Library`, `~/Library/Caches`, `~/Downloads`), rejects symlinks and symlink escapes outside authorized scan roots, and validates `tmutil` snapshot tokens (`^\d{4}-\d{2}-\d{2}-\d{6}$`).
   - [RunningAppInspector.swift](../Sources/CleanThyMacCore/Safety/RunningAppInspector.swift): Inspects `NSWorkspace.shared.runningApplications` and installed apps across `/Applications`, `/System/Applications`, and `~/Applications` to flag active-app cache conflicts and identify genuine orphaned app leftovers.

3. **Hidden Bloat Scanners**
   - [ScannerProtocol.swift](../Sources/CleanThyMacCore/Scanners/ScannerProtocol.swift): Bounded concurrent folder mapper (`ScannerHelpers.concurrentMap`, max 6 workers) for saturating Apple Silicon SSD queues safely.
   - [DeveloperToolchainScanner.swift](../Sources/CleanThyMacCore/Scanners/DeveloperToolchainScanner.swift): Scans Xcode `DerivedData`, `Archives`, `DeviceSupport`, `CoreSimulator`, Homebrew, npm, pnpm, Yarn, pip, uv, Cargo, Gradle, CocoaPods, SwiftPM caches, plus warning-gated Docker/OrbStack VM disks.
   - [HiddenSystemHogsScanner.swift](../Sources/CleanThyMacCore/Scanners/HiddenSystemHogsScanner.swift): Surfaces Time Machine local APFS snapshots (`tmutil listlocalsnapshots /`), historical crash/diagnostic logs (>7 days), Mail attachment downloads, and orphaned Application Support/Container folders (>30 days untouched with no matching installed app).
   - [BrowserAndAppCachesScanner.swift](../Sources/CleanThyMacCore/Scanners/BrowserAndAppCachesScanner.swift): Targets regenerable caches only for Safari, Chrome, Arc, Brave, Firefox, VS Code, Slack, Discord, Spotify, Figma, Teams, and third-party `~/Library/Caches` entries—excluding cookies, history, bookmarks, and logins.
   - [StaleInstallersScanner.swift](../Sources/CleanThyMacCore/Scanners/StaleInstallersScanner.swift): Surfaces forgotten `.dmg`/`.pkg`/`.mpkg`/`.iso`/`.xip` installers (>14 days) and large archives (>100 MB, >30 days) in `~/Downloads` as `reviewRequired` (unselected by default).
   - [ScanCoordinator.swift](../Sources/CleanThyMacCore/Scanners/ScanCoordinator.swift): Runs all scanners concurrently via `TaskGroup` with an `OSAllocatedUnfairLock`-backed 60ms progress coalescer, deduplicates results, and reports Full Disk Access status.

4. **Approve & Apply Execution, Audit & Lifetime Impact**
   - [CleanupApplier.swift](../Sources/CleanThyMacCore/Execution/CleanupApplier.swift): Re-validates paths immediately before deletion (TOCTOU protection), skips running apps by default, supports **Dry-Run Simulation**, defaults to **Move to Trash** (`FileManager.trashItem`), and supports opt-in permanent deletion.
   - [PrivilegeRunner.swift](../Sources/CleanThyMacCore/Execution/PrivilegeRunner.swift): Triggers macOS admin authentication (`osascript` with administrator privileges) only for user-approved Time Machine snapshot deletion.
   - [AuditLogger.swift](../Sources/CleanThyMacCore/Execution/AuditLogger.swift): Persists `audit-log.json` and cumulative `lifetime-stats.json` (in-memory cached; excludes dry-runs; preserves lifetime totals even if verbose logs are cleared).

5. **Native SwiftUI & AppKit UI + Packaging**
   - [CleanThyMacApp.swift](../Sources/CleanThyMac/CleanThyMacApp.swift), [CleanerViewModel.swift](../Sources/CleanThyMac/ViewModels/CleanerViewModel.swift), [SidebarView.swift](../Sources/CleanThyMac/Views/SidebarView.swift), [OverviewScanView.swift](../Sources/CleanThyMac/Views/OverviewScanView.swift), [LifetimeImpactCard.swift](../Sources/CleanThyMac/Views/LifetimeImpactCard.swift), [CategoryDetailView.swift](../Sources/CleanThyMac/Views/CategoryDetailView.swift) (with `NSCache`-backed `IconCache`), [ApproveApplySheet.swift](../Sources/CleanThyMac/Views/ApproveApplySheet.swift), [ApplyingAndCompletionViews.swift](../Sources/CleanThyMac/Views/ApplyingAndCompletionViews.swift), [AuditHistoryView.swift](../Sources/CleanThyMac/Views/AuditHistoryView.swift).
   - [generate_icon.swift](../scripts/generate_icon.swift) & [build_app.sh](../scripts/build_app.sh): Renders a minimal obsidian-slate CoreGraphics squircle icon with platinum & mint-emerald split ring and 4-point vector glint, builds release with `-dead_strip` + `strip -x`, packages `dist/CleanThyMac.app`, and signs with `codesign`.

---

## Verification & Results

- **Automated Tests** ([CleanThyMacTests.swift](../Sources/CleanThyMacTests/CleanThyMacTests.swift) — 11 tests across 4 suites):
  - All **11/11 tests passed** in `0.011s`, covering `SafetyPolicy` protected paths & symlink escapes, `APFSSizer`, `TimeMachineSnapshotParser`, `DeveloperToolchainScanner` running-Xcode flagging, `HiddenSystemHogsScanner` orphan filtering, `BrowserAndAppCachesScanner` cookie/login exclusion, `StaleInstallersScanner` review gating, `CleanupApplier` dry-run/permanent-delete/TOCTOU behavior, and `LifetimeImpactStats` dry-run exclusion & log-clear preservation.
- **Release Optimization & Bundle Verification**:
  - Release executable shrunk to **`976 KB`** (`dist/CleanThyMac.app` total: **`2.1 MB`**).
  - `file dist/CleanThyMac.app/Contents/MacOS/CleanThyMac` confirmed `Mach-O 64-bit executable arm64`.
  - `otool -L` confirmed pure native Apple frameworks (`AppKit`, `Charts`, `CoreFoundation`, `Foundation`, `SwiftUI`).
  - `sips` confirmed `AppIcon.icns` (`1024×1024`, `icns`).
  - `codesign --verify --deep --strict --verbose=2 /Applications/CleanThyMac.app` passed (`valid on disk`, `satisfies its Designated Requirement`).
  - Live process check (`PID 6959` / `PID 7456`): **`0.0%` CPU** at rest, **`~83.7 MB` RSS** (`0.3%` RAM).
- **Documentation & Automation**:
  - README screenshots are rendered from the real SwiftUI views via the hidden `--render-screenshots` flag, using deterministic sample data (`ScreenshotRenderer.swift`).
  - GitHub Actions (`.github/workflows/ci.yml`) builds, tests, packages, and verifies the app on macOS on every push.
  - `scripts/test.sh` runs the same 11-test suite on machines that only have Apple Command Line Tools.
- **Distribution**:
  - Published to `https://github.com/codesss009/clean-thy-mac` with Releases **`v1.0.0`** and **`v1.1.0`** (`CleanThyMac-macOS-arm64.zip`).
