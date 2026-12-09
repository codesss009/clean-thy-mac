# CleanThyMac

A **native macOS** disk cleanup utility built in Swift 6, SwiftUI, AppKit, and Swift Charts—designed to uncover hidden macOS storage buildup with an explicit, verifiable **Scan → Present → Approve → Apply** workflow.

- **True Native App (~2.0 MB bundle, ~958 KB binary)**: Zero Electron, zero WebViews, zero localhost server, zero background daemons, and zero network/telemetry calls.
- **Trash-First & Reversible**: Moves approved items to macOS Trash (`FileManager.trashItem`) by default so you can restore anything anytime.
- **Built-in Dry-Run Mode**: Simulate any cleanup and inspect the exact item-by-item plan before touching disk.

---

## Table of Contents

1. [Why You Can Trust CleanThyMac](#-why-you-can-trust-cleanthymac)
2. [Hidden Bloat Categories](#-hidden-bloat-categories)
3. [Download & Install](#-download--install)
4. [Step-by-Step Workflow](#-step-by-step-workflow)
5. [Build & Verify From Source](#-build--verify-from-source)
6. [Architecture](#-architecture)

---

## Why You Can Trust CleanThyMac

Cleaning utilities should never act as a black box. CleanThyMac enforces multiple independent safety layers in [SafetyPolicy.swift](Sources/CleanThyMacCore/Safety/SafetyPolicy.swift) and [CleanupApplier.swift](Sources/CleanThyMacCore/Execution/CleanupApplier.swift):

1. **Nothing Is Deleted Automatically**
   - Scanning is 100% read-only.
   - `Caution` and `Review Required` items default to **unselected**—only explicitly safe, regenerable caches (when their owning app is closed) are pre-selected, and you still confirm everything in the **Approve** sheet.
2. **Immutable Protected-Path Denylist**
   - **System roots** (`/System`, `/usr`, `/bin`, `/sbin`, `/Library/Apple`, `/private/var/db`, `/private/var/vm`, `/Applications`) are permanently blocked.
   - **Critical user data** (`~/Documents`, `~/Desktop`, `~/Pictures`, `~/Movies`, `~/Music`, `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/Library/Keychains`, `~/Library/Messages`, `~/Library/Application Support/MobileSync`) is permanently blocked.
   - **Browser & app credentials/history** (`Cookies`, `Login Data`, `Web Data`, `Local Storage`, `IndexedDB`, `Bookmarks.plist`, `History.db`, `chat.db`, `.keychain-db`) are explicitly rejected.
   - **Parent roots** (`~`, `~/Library`, `~/Library/Caches`, `~/Downloads`, etc.) can never be deleted directly—only verified child entries inside authorized scan roots.
3. **Symlink & TOCTOU Protection**
   - [APFSSizer.swift](Sources/CleanThyMacCore/Utils/APFSSizer.swift) uses Darwin `fts_open` with `FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV`, so symlinks are never traversed and mount points are never crossed.
   - Immediately prior to deleting any item, `CleanupApplier` re-runs `SafetyPolicy.validateDeletionCandidate(url:authorizedRoot:)` to reject any symlink or path-traversal change that occurred after the scan.
4. **Running-App Conflict Guard**
   - [RunningAppInspector.swift](Sources/CleanThyMacCore/Safety/RunningAppInspector.swift) checks `NSWorkspace.shared.runningApplications`. Active-app caches are flagged with an **App Running** badge, unselected by default, and skipped during Apply unless you override the option.
5. **Trash-First + Dry-Run + Local Audit Log**
   - Deletion defaults to **Move to Trash (Recommended)**. Permanent deletion requires selecting **Delete Permanently** and confirming the warning.
   - Every cleanup and dry-run is recorded locally in `~/Library/Application Support/CleanThyMac/audit-log.json`, and cumulative real space reclaimed is tracked in `lifetime-stats.json` (excluding dry-runs).
6. **Least-Privilege Elevation**
   - User-space caches require zero admin privileges.
   - macOS administrator authentication (`tmutil deletelocalsnapshots <YYYY-MM-DD-HHMMSS>`) is requested **only** if you explicitly select and approve Time Machine local APFS snapshots.

---

## Hidden Bloat Categories

CleanThyMac focuses on data that accumulates silently and rarely surfaces clearly in Finder or **System Settings → Storage**:

| Category | What It Finds | Default Risk Tier |
| --- | --- | --- |
| **Developer & Toolchain** | Xcode `DerivedData`, `Archives`, `DeviceSupport`, `CoreSimulator` caches, Homebrew bottles, `npm`, `pnpm`, `Yarn`, `pip`, `uv`, `Cargo`, `Gradle`, `CocoaPods`, `SwiftPM` caches; Docker/OrbStack VM disk warnings | `Safe` (caches) / `Caution` (Archives, DeviceSupport) / `Review Required` (Docker/OrbStack VMs) |
| **Hidden System Storage** | Time Machine local APFS snapshots (`tmutil listlocalsnapshots /`), Crash/Diagnostic logs (>7 days), Mail attachment download copies, orphaned `Application Support` & `Containers` (>30 days untouched with no matching installed app) | `Safe` (old logs) / `Caution` (snapshots, Mail downloads, orphans) |
| **Browsers & App Caches** | Regenerable GPU, shader, and media caches for Safari, Chrome, Arc, Brave, Firefox, VS Code, Slack, Discord, Spotify, Figma, Microsoft Teams, and third-party `~/Library/Caches` | `Safe` (never touches cookies, bookmarks, history, or logins) |
| **Forgotten Installers** | Stale `.dmg`, `.pkg`, `.mpkg`, `.iso`, `.xip` installers (>14 days) and large archives (>100 MB, >30 days) in `~/Downloads` | `Review Required` (always unselected by default) |

---

## Download & Install

> **Requirements:** macOS 14.0+ (macOS 15 Sequoia recommended), Apple Silicon (`arm64`).

### Option A: Download the Pre-Built App (Recommended)

1. Go to the [**Latest Release**](https://github.com/codesss009/clean-thy-mac/releases/latest) page and download **`CleanThyMac-macOS-arm64.zip`**.
2. Double-click the `.zip` file to extract **`CleanThyMac.app`**.
3. Drag **`CleanThyMac.app`** into your **`/Applications`** folder.
4. **First-Launch Verification Note (Gatekeeper):**
   CleanThyMac is locally/ad-hoc code-signed (`codesign --sign -`) rather than notarized with a paid Apple Developer account. If macOS says *"CleanThyMac cannot be opened because the developer cannot be verified"*:
   - **Via System Settings:** Click **Cancel**, open **System Settings → Privacy & Security**, scroll down to **Security**, and click **Open Anyway** next to CleanThyMac.
   - **Or via Terminal (one-time):**
     ```bash
     xattr -dr com.apple.quarantine /Applications/CleanThyMac.app
     open /Applications/CleanThyMac.app
     ```
   - You can also verify the app links only standard Apple frameworks (`AppKit`, `Charts`, `Foundation`, `SwiftUI`):
     ```bash
     otool -L /Applications/CleanThyMac.app/Contents/MacOS/CleanThyMac
     ```

### Option B: Build & Install From Source

Requires Apple Command Line Tools (`xcode-select --install`) or Xcode:

```bash
git clone https://github.com/codesss009/clean-thy-mac.git
cd clean-thy-mac
./scripts/build_app.sh
ditto dist/CleanThyMac.app /Applications/CleanThyMac.app
open /Applications/CleanThyMac.app
```

---

## Step-by-Step Workflow

### 1. Scan (`⌘R`)
- Launch **CleanThyMac** and click **Scan Mac** (or press `⌘R`).
- If macOS restricts access to Mail/protected containers, a **Limited Disk Access** banner appears in the bottom-left sidebar with a button to open **System Settings → Privacy & Security → Full Disk Access** (optional—CleanThyMac works fine without it, and simply skips restricted folders).

### 2. Present
- Inspect the **Smart Overview** breakdown chart or click any category in the sidebar.
- Every candidate shows its **APFS allocated size**, **Risk badge** (`Safe`, `Caution`, `Review Required`), and any **App Running** or **Admin** indicators.
- Click the **`i`** icon on any row to read *why* it is safe or hidden, or click the **folder icon** to **Reveal in Finder** before making a decision.

### 3. Approve (`⌘↩`)
- Toggle checkboxes as desired, or use **Select Safe**, **Select All**, and **Deselect** per category.
- Click **Review & Apply** (`⌘↩`) to open the confirmation sheet:
  - Review the itemized category breakdown and any Caution/Admin/Running-App notices.
  - Keep **Move to Trash (Recommended)** selected, or switch to **Delete Permanently** if intended.
  - Optionally enable **Dry-Run Simulation** to preview the exact execution log without changing any files.

### 4. Apply & Track Lifetime Impact
- Click **Move X to Trash** (or **Simulate Cleanup** in Dry-Run mode).
- View the completion summary, click **Open Trash** to inspect moved items, or open **Audit History** to inspect past runs and your **Lifetime Space Reclaimed** breakdown (dry-runs are excluded from lifetime totals).

---

## Build & Verify From Source

Run the automated test suite (11 unit & integration tests covering `SafetyPolicy`, symlink/TOCTOU blocks, `APFSSizer`, all 4 scanners, `CleanupApplier`, and `LifetimeImpactStats`):

```bash
swift test
```

> **Note for macOS Command Line Tools users:** `./scripts/build_app.sh` automatically applies a temporary `/tmp` shim if Apple's Command Line Tools has leftover duplicate `module.modulemap` / `.private.swiftinterface` files.

---

## Architecture

```text
Package.swift
├── Sources/CleanThyMacCore/
│   ├── Models/CleanupModels.swift         # ScanItem, RiskLevel, LifetimeImpactStats, ByteFormat
│   ├── Safety/
│   │   ├── SafetyPolicy.swift             # Protected roots, symlink & TOCTOU validation
│   │   └── RunningAppInspector.swift      # Installed & running app inventory
│   ├── Utils/APFSSizer.swift              # Darwin fts_open physical block sizer
│   ├── Scanners/
│   │   ├── ScannerProtocol.swift          # Bounded concurrent directory mapper
│   │   ├── DeveloperToolchainScanner.swift
│   │   ├── HiddenSystemHogsScanner.swift
│   │   ├── BrowserAndAppCachesScanner.swift
│   │   ├── StaleInstallersScanner.swift
│   │   └── ScanCoordinator.swift          # Concurrent scan orchestrator + 60ms coalescer
│   └── Execution/
│       ├── CleanupApplier.swift           # TOCTOU-checked Trash/Permanent/Snapshot execution
│       ├── PrivilegeRunner.swift          # Validated tmutil snapshot elevation
│       └── AuditLogger.swift              # audit-log.json & lifetime-stats.json persistence
├── Sources/CleanThyMac/                   # Native SwiftUI + AppKit desktop UI
├── Sources/CleanThyMacTests/              # Swift Testing suite (11 tests)
├── Resources/Info.plist
└── scripts/
    ├── generate_icon.swift                # CoreGraphics 1024x1024 squircle icon generator
    └── build_app.sh                       # Release build, .icns packager, strip -x, codesign
```

---

## Design & Verification Docs

- [Implementation Plan](docs/implementation_plan.md)
- [Implementation Walkthrough & Test Results](docs/walkthrough.md)
