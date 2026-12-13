# CleanThyMac — Native macOS Cleanup App Implementation Plan

## Goal Description

Build **CleanThyMac**, a true native macOS desktop application (Swift 6 / SwiftUI + AppKit, packaged as a standalone `.app` bundle with zero localhost/web runtime) that replicates the polish, clarity, and safety of CleanMyMac around a strict **Scan → Present → Approve → Apply** workflow.

The app surfaces hidden macOS storage buildup that rarely appears cleanly in Finder or **System Settings → General → Storage**—such as APFS Time Machine local snapshots, Xcode/toolchain caches, orphaned app leftovers, regenerable browser/Electron caches, diagnostic logs, and forgotten installers—while protecting critical user and system data via immutable path guardrails, running-app detection, Trash-first deletion, and full audit logging.

---

## Key Design Notes

> [!IMPORTANT]
> **Build & Distribution Without Xcode.app**: Target environment runs macOS 15.7.7 (arm64) with Apple Swift 6.1.2 (Command Line Tools) and no `/Applications/Xcode.app`. The project is structured as a pure Swift Package Manager (`Package.swift`) macOS executable with zero third-party dependencies, paired with a build/bundle script (`scripts/build_app.sh`) that compiles the release binary, constructs `dist/CleanThyMac.app` (`Info.plist`, app icon), and ad-hoc signs it with `codesign`—making it launchable directly via Finder or `open dist/CleanThyMac.app`.

> [!WARNING]
> **Full Disk Access & Admin Elevation Scope**:
> - Certain hidden storage locations (e.g., `~/Library/Mail` attachment caches, protected app containers) require **Full Disk Access (FDA)** granted by the user in *System Settings → Privacy & Security → Full Disk Access*. CleanThyMac detects missing FDA gracefully, scans everything permitted, and displays an inline permission banner with a one-click jump to System Settings rather than failing silently.
> - **Time Machine local snapshots** (`tmutil listlocalsnapshots`) can be inspected without admin rights, while thinning/deleting snapshots (`tmutil deletelocalsnapshots`) requires administrator elevation. CleanThyMac only triggers the standard macOS admin prompt during **Apply** if the user explicitly selects and approves snapshot items.

---

## Architecture & Workflow

```mermaid
stateDiagram-v2
    [*] --> Idle: Launch CleanThyMac.app
    Idle --> Scanning: User clicks "Scan Mac"
    Scanning --> Presenting: Categorized ScanReport ready
    Presenting --> Approving: User reviews items & toggles selection
    Approving --> Presenting: User adjusts selection / cancels
    Approving --> Applying: User confirms Apply Sheet (Trash / Permanent)
    Applying --> Completed: CleanupResult + AuditLog saved
    Completed --> Idle: "Done" / "Scan Again"
```

```mermaid
flowchart LR
    subgraph Engine["CleanThyMacCore (Testable Library Target)"]
        Scanners["Modular Scanners\n(Dev, Hidden macOS, Browsers/Apps, Installers)"]
        Sizer["APFS Block Sizer\n(Darwin fts_open / st_blocks)"]
        Guard["SafetyPolicy & RunningAppInspector\n(Denylist, Symlink/Realpath, Running Apps)"]
        Planner["ApprovalPlan\n(Risk Tiers + Conflicts)"]
        Applier["CleanupApplier\n(Trash / Permanent / tmutil + AuditLog)"]
    end

    Scanners --> Sizer --> Guard --> Planner --> Applier
```

### Core Safety Invariants

1. **Immutable Protected-Path Denylist (`SafetyPolicy`)**:
   - Hard-blocked system roots: `/System`, `/usr`, `/bin`, `/sbin`, `/Library/Apple`, `/private/var/db`, `/private/var/vm`, `/Applications`.
   - Hard-blocked user critical data: `~/Documents`, `~/Desktop`, `~/Pictures`, `~/Movies`, `~/Music`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/Library/Keychains`, `~/Library/Messages/chat.db`, `~/Library/Safari/Bookmarks.plist`, `~/Library/Safari/History.db`, browser `Cookies` / `Login Data` / `Local Storage` / `IndexedDB`, and `~/Library/Application Support/MobileSync/Backup`.
   - Parent-root protection: Never allow deletion of `/`, `~`, `~/Library`, `~/Library/Caches`, `~/Downloads`, or `~/Library/Application Support` themselves—only verified leaf/child entries inside approved target roots.
2. **TOCTOU & Symlink Defense (`SafetyPolicy`)**:
   - Resolve `realpath` / `resolvingSymlinksInPath()` both at **Scan** time and again immediately prior to **Apply** deletion.
   - Verify the canonical path stays strictly inside the scanner's authorized base directory and does not traverse via symlinks into protected roots.
3. **Running-App Conflict Awareness (`RunningAppInspector`)**:
   - Cross-reference `NSWorkspace.shared.runningApplications` against candidate app/browser cache bundle IDs and names.
   - Flag active-app caches with an `"App Running"` warning badge and exclude them from default auto-selection unless explicitly approved by the user (or after quitting the app).
4. **Risk Tiers & Selection Defaults**:
   - **Safe (`safe`)**: Auto-selected after scan (e.g., regenerable `~/Library/Caches` children, Xcode `DerivedData`, Homebrew bottle cache, browser `Cache`/`GPUCache`/`Code Cache`, CrashReporter logs).
   - **Caution (`caution`)**: Unselected by default; requires explicit opt-in (e.g., orphaned App Support/Containers verified absent from installed apps AND unmodified for >30 days, Time Machine local snapshots, Xcode `Archives` & `DeviceSupport`).
   - **Review Required (`reviewRequired`)**: Never auto-selected; highlighted with extra detail (e.g., `.dmg`/`.pkg`/`.iso` installers in `~/Downloads` older than 14 days, Docker/OrbStack VM disk blobs).
5. **Trash-First Deletion + Dry-Run + Audit Log**:
   - Default action uses `FileManager.default.trashItem(at:resultingItemURL:)` so users can restore via macOS Trash.
   - Permanent deletion (`removeItem`) is gated behind an explicit toggle + confirmation warning in the Apply sheet.
   - Every Apply run writes a structured JSON entry to `~/Library/Application Support/CleanThyMac/audit-log.json` and supports a Dry-Run simulation mode for verification.

---

## Implemented Components

### Package & App Bundle Infrastructure

#### [Package.swift](../Package.swift)
- Swift 6.0 tools version, `.macOS(.v14)` platform target (supports macOS 14+ & macOS 15 Sequoia).
- Targets:
  - `CleanThyMacCore` (library): All models, safety engine, APFS sizing, scanners, privilege runner, cleanup applier, audit logger.
  - `CleanThyMac` (executable): SwiftUI + AppKit native macOS application depending on `CleanThyMacCore`.
  - `CleanThyMacTests` (testTarget): Unit and integration tests using Swift Testing.

#### [Resources/Info.plist](../Resources/Info.plist)
- Bundle metadata (`CFBundleIdentifier`: `com.cleanthymac.app`, `LSMinimumSystemVersion`: `14.0`, `NSHighResolutionCapable`: `true`, `LSApplicationCategoryType`: `public.app-category.utilities`).

#### [scripts/generate_icon.swift](../scripts/generate_icon.swift) & [scripts/build_app.sh](../scripts/build_app.sh)
- Generates a 1024×1024 CoreGraphics macOS squircle icon, builds `swift build -c release -Xlinker -dead_strip`, strips local/debug symbols (`strip -x`), assembles `dist/CleanThyMac.app/Contents/{MacOS,Resources,Info.plist}`, and applies `codesign --force --deep --sign -`.

---

### Core Models & Safety Engine (`Sources/CleanThyMacCore`)

- [CleanupModels.swift](../Sources/CleanThyMacCore/Models/CleanupModels.swift): `BloatCategory`, `RiskLevel`, `ItemKind`, `DeletionMode`, `ScanItem`, `DiskVolumeOverview`, `ScanProgressUpdate`, `ScanReport`, `CleanupOutcome`, `AuditLogEntry`, `LifetimeImpactStats`, and `ByteFormat`.
- [SafetyPolicy.swift](../Sources/CleanThyMacCore/Safety/SafetyPolicy.swift): Immutable protected-path denylist, parent-root guard, symlink/TOCTOU check, and snapshot token validator.
- [RunningAppInspector.swift](../Sources/CleanThyMacCore/Safety/RunningAppInspector.swift): Active & installed app inventory across `/Applications`, `/System/Applications`, and `~/Applications`.
- [APFSSizer.swift](../Sources/CleanThyMacCore/Utils/APFSSizer.swift): APFS block-allocated traversal and `DiskVolumeInspector`.

---

### Hidden Bloat Scanners (`Sources/CleanThyMacCore/Scanners`)

- [ScannerProtocol.swift](../Sources/CleanThyMacCore/Scanners/ScannerProtocol.swift): `BloatScanner` protocol, testable `ScanContext`, and bounded concurrent directory mapper (`ScannerHelpers.concurrentMap`).
- [DeveloperToolchainScanner.swift](../Sources/CleanThyMacCore/Scanners/DeveloperToolchainScanner.swift): Xcode `DerivedData`, `Archives`, `DeviceSupport`, `CoreSimulator`, Homebrew, npm, pnpm, Yarn, pip, uv, Cargo, Gradle, CocoaPods, SwiftPM, and review-gated Docker/OrbStack VM disks.
- [HiddenSystemHogsScanner.swift](../Sources/CleanThyMacCore/Scanners/HiddenSystemHogsScanner.swift): Time Machine local APFS snapshots (`tmutil listlocalsnapshots /`), crash/diagnostic logs (>7 days), Mail attachment downloads, and orphaned App Support/Containers (>30 days untouched with no matching installed app).
- [BrowserAndAppCachesScanner.swift](../Sources/CleanThyMacCore/Scanners/BrowserAndAppCachesScanner.swift): Regenerable caches for Safari, Chrome, Arc, Brave, Firefox, VS Code, Slack, Discord, Spotify, Figma, Microsoft Teams, and third-party `~/Library/Caches`.
- [StaleInstallersScanner.swift](../Sources/CleanThyMacCore/Scanners/StaleInstallersScanner.swift): Stale `.dmg`/`.pkg`/`.mpkg`/`.iso`/`.xip` installers (>14 days) and large archives (>100 MB, >30 days) in `~/Downloads` (always `reviewRequired`, unselected by default).
- [ScanCoordinator.swift](../Sources/CleanThyMacCore/Scanners/ScanCoordinator.swift): Concurrent `TaskGroup` scanner orchestrator with 60ms coalesced progress updates and Full Disk Access detection.

---

### Apply, Privileges & Audit Layer (`Sources/CleanThyMacCore/Execution`)

- [PrivilegeRunner.swift](../Sources/CleanThyMacCore/Execution/PrivilegeRunner.swift): Optional admin-elevated snapshot deletion (`tmutil deletelocalsnapshots <YYYY-MM-DD-HHMMSS>`) strictly validated against `^\d{4}-\d{2}-\d{2}-\d{6}$`.
- [CleanupApplier.swift](../Sources/CleanThyMacCore/Execution/CleanupApplier.swift): Re-validates paths immediately before deletion (TOCTOU protection), skips running apps by default, supports **Dry-Run Simulation**, defaults to **Move to Trash**, and records results.
- [AuditLogger.swift](../Sources/CleanThyMacCore/Execution/AuditLogger.swift): Persists `audit-log.json` and cumulative `lifetime-stats.json` (excluding dry-runs).

---

### Native SwiftUI / AppKit UI (`Sources/CleanThyMac`)

- [CleanThyMacApp.swift](../Sources/CleanThyMac/CleanThyMacApp.swift): `@main` `App` entry point with `NavigationSplitView` and `⌘R` / `⌘↩` shortcuts.
- [CleanerViewModel.swift](../Sources/CleanThyMac/ViewModels/CleanerViewModel.swift): `@Observable @MainActor` state machine driving `idle → scanning → presenting → applying → completed`.
- [SidebarView.swift](../Sources/CleanThyMac/Views/SidebarView.swift): Category navigation, live byte pills, Lifetime Reclaimed shortcut, and Full Disk Access status.
- [OverviewScanView.swift](../Sources/CleanThyMac/Views/OverviewScanView.swift): Disk ring, live scan progress, Swift Charts category breakdown donut, and [LifetimeImpactCard.swift](../Sources/CleanThyMac/Views/LifetimeImpactCard.swift).
- [CategoryDetailView.swift](../Sources/CleanThyMac/Views/CategoryDetailView.swift): Search, sort, risk & running-app badges, cached file icons, info rationale popover, and **Reveal in Finder**.
- [ApproveApplySheet.swift](../Sources/CleanThyMac/Views/ApproveApplySheet.swift), [ApplyingAndCompletionViews.swift](../Sources/CleanThyMac/Views/ApplyingAndCompletionViews.swift), [AuditHistoryView.swift](../Sources/CleanThyMac/Views/AuditHistoryView.swift).

---

## Verification Plan

### Automated Tests (`Sources/CleanThyMacTests`)

- `SafetyPolicyTests`: Protected roots, parent-root rejection, browser sensitive components, symlink escape rejection, and snapshot token regex validation.
- `APFSSizerTests`: Accurate allocated-size summation and symlink non-traversal.
- `ScannerTests`: `TimeMachineSnapshotParser`, `DeveloperToolchainScanner` running-Xcode flagging, `HiddenSystemHogsScanner` orphan detection, `BrowserAndAppCachesScanner` cookie/login exclusion, and `StaleInstallersScanner`.
- `CleanupApplierTests`: Dry-Run, permanent delete, TOCTOU symlink-swap rejection, `AuditLogEntry` persistence, and `LifetimeImpactStats` aggregation & dry-run exclusion.

Commands:
```bash
swift test
./scripts/build_app.sh
codesign --verify --deep --strict dist/CleanThyMac.app
```
