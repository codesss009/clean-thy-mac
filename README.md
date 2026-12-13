<div align="center">
  <img src="docs/assets/banner.svg" alt="CleanThyMac — native macOS storage cleanup with a safety-first workflow" width="100%">

  <h3>Reclaim hidden macOS storage — without gambling with your files.</h3>

  <p>
    A native Swift 6 + SwiftUI cleanup utility built around one promise:<br>
    <b>Scan → Present → Approve → Apply.</b> Nothing is deleted until you say so.
  </p>

  <p>
    <a href="https://github.com/codesss009/clean-thy-mac/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/codesss009/clean-thy-mac?color=2DD4BF&label=release"></a>
    <a href="https://github.com/codesss009/clean-thy-mac/actions/workflows/ci.yml"><img alt="CI status" src="https://img.shields.io/github/actions/workflow/status/codesss009/clean-thy-mac/ci.yml?branch=main&label=CI"></a>
    <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white">
    <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white">
    <img alt="arm64 native" src="https://img.shields.io/badge/arm64-native-2DD4BF">
    <img alt="MIT License" src="https://img.shields.io/badge/license-MIT-2DD4BF">
    <a href="https://github.com/codesss009/clean-thy-mac/stargazers"><img alt="GitHub stars" src="https://img.shields.io/github/stars/codesss009/clean-thy-mac?style=social"></a>
  </p>

  <p>
    <a href="#download--install">Download</a> ·
    <a href="#build-from-source">Build from source</a> ·
    <a href="#safety-model">Safety model</a> ·
    <a href="#architecture">Architecture</a> ·
    <a href="docs/implementation_plan.md">Design docs</a>
  </p>
</div>

<br>

<img src="docs/assets/overview.png" alt="CleanThyMac Smart Overview showing 47.45 GB of hidden bloat across four categories" width="100%">

<p align="center">
  <i>Smart Overview with category breakdown, disk usage, and lifetime impact. Screenshots use deterministic sample data.</i>
</p>

---

## Why CleanThyMac?

macOS hides an enormous amount of storage in places Finder never surfaces clearly: Xcode's
`DerivedData`, simulator runtimes, APFS Time Machine snapshots, abandoned `Application Support`
folders, Electron caches, and installers you forgot you downloaded. Most cleanup tools ask you to
trust a black box with `rm -rf` privileges.

CleanThyMac takes the opposite approach. It shows you every candidate with its size, risk tier, and
a plain-English rationale — then waits for your approval. It is small, native, auditable, and
offline by design.

| | |
| --- | --- |
| **Genuinely native** | ~2 MB `.app`, ~1 MB binary. No Electron, WebView, localhost server, background daemon, or third-party SDK. |
| **Trash-first** | Approved items move to macOS Trash by default, so every cleanup is reversible. Permanent deletion is an explicit opt-in. |
| **Dry-run ready** | Simulate any cleanup and inspect the item-by-item plan before touching disk. |
| **Immutable safety policy** | An in-code denylist blocks system roots, documents, photos, SSH keys, keychains, cookies, logins, and symlink escapes. |
| **Running-app aware** | Detects active apps, flags their caches with an **App Running** badge, and skips them by default. |
| **Local audit trail** | Every run is recorded in `~/Library/Application Support/CleanThyMac/audit-log.json`. No cloud, no telemetry. |
| **Open and hackable** | MIT licensed, zero dependencies, and a testable core separated from the UI. |

## What it finds

| Category | Examples | Default risk |
| --- | --- | --- |
| **Developer & Toolchain** | Xcode `DerivedData`, `Archives`, `DeviceSupport`, CoreSimulator caches, Homebrew bottles, npm/pnpm/Yarn/pip/uv/Cargo/Gradle/CocoaPods/SwiftPM caches, Docker & OrbStack VM disk warnings | `Safe` for caches;<br>`Caution` for Archives/DeviceSupport;<br>`Review` for VM disks |
| **Hidden System Storage** | Time Machine local APFS snapshots, crash & diagnostic logs older than 7 days, Mail attachment copies, orphaned `Application Support` and `Containers` older than 30 days with no installed app | `Safe` for old logs;<br>`Caution` for snapshots, Mail downloads, orphans |
| **Browsers & App Caches** | Regenerable GPU, shader, and media caches for Safari, Chrome, Arc, Brave, Firefox, VS Code, Slack, Discord, Spotify, Figma, Teams, and third-party `~/Library/Caches` | `Safe` — cookies, history, bookmarks, and logins are always excluded |
| **Forgotten Installers** | Stale `.dmg`, `.pkg`, `.mpkg`, `.iso`, `.xip` files older than 14 days and large archives over 100 MB / 30 days in `~/Downloads` | `Review` — never pre-selected |

Sizes are measured as **APFS allocated bytes** (`st_blocks * 512`) using Darwin `fts_open` with
`FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV`, so sparse files are reported honestly, symlinks are never
followed, and mount points are never crossed.

---

## Download & install

> **Requirements:** macOS 14 Sonoma or later (macOS 15 Sequoia recommended), Apple Silicon (`arm64`).
> Building from source also works on Intel Macs.

### Option A — Pre-built app (recommended)

1. Open the [**latest release**](https://github.com/codesss009/clean-thy-mac/releases/latest) and
   download **`CleanThyMac-macOS-arm64.zip`**.
2. Unzip it and drag **`CleanThyMac.app`** into **`/Applications`**.
3. On first launch, if Gatekeeper complains that the developer cannot be verified:

   - Open **System Settings → Privacy & Security**, scroll to **Security**, and click
     **Open Anyway** next to CleanThyMac, **or**
   - clear the quarantine flag once from Terminal:

     ```bash
     xattr -dr com.apple.quarantine /Applications/CleanThyMac.app
     open /Applications/CleanThyMac.app
     ```

The release is ad-hoc signed (`codesign --sign -`) rather than notarized with a paid Apple
Developer account. You can verify that it links only Apple frameworks:

```bash
otool -L /Applications/CleanThyMac.app/Contents/MacOS/CleanThyMac
```

### Option B — Build from source

```bash
git clone https://github.com/codesss009/clean-thy-mac.git
cd clean-thy-mac
./scripts/build_app.sh
open dist/CleanThyMac.app
```

`build_app.sh` compiles a release binary, generates the app icon, assembles the `.app` bundle,
strips private symbols, and ad-hoc signs it. To install:

```bash
ditto dist/CleanThyMac.app /Applications/CleanThyMac.app
```

---

## How it works

### 1. Scan — `⌘R`

Read-only traversal of four scanner families. If macOS privacy protections hide Mail or other
protected containers, a **Limited Disk Access** banner appears with a one-click jump to Full Disk
Access settings. The app still works without it; restricted folders are simply skipped.

### 2. Present

Browse the Smart Overview or a category. Every row shows its APFS size, risk badge, and any
**App Running** or **Admin** indicator. Click the info button for *why* an item is considered safe
or hidden, or reveal it in Finder before deciding.

<img src="docs/assets/developer-detail.png" alt="Developer & Toolchain detail view with risk badges and per-item rationale" width="100%">

### 3. Approve — `⌘↩`

Choose items manually or use **Select Safe**, **Select All**, and **Deselect** per category. The
confirmation sheet summarizes sizes, risk flags, running-app conflicts, and whether admin rights
are required.

- **Move to Trash (Recommended)** is the default.
- **Delete Permanently** requires an explicit switch and a confirmation warning.
- **Dry-Run Simulation** previews the exact execution log without changing a byte.

### 4. Apply & audit

Watch item-by-item progress, then inspect the completion summary, open Trash, or review the local
Audit History and lifetime reclaimed total. Dry-runs are recorded but excluded from lifetime stats.

<img src="docs/assets/audit-history.png" alt="Audit History with lifetime reclaimed stats and per-run details" width="100%">

---

## Safety model

Cleaning utilities should never be a black box. CleanThyMac enforces independent layers of defense:

1. **No automatic deletion**
   Scanning is entirely read-only. Only explicitly safe, regenerable caches are pre-selected — and
   only when their owning app is closed. `Caution` and `Review Required` items always start
   unselected.

2. **Immutable protected-path denylist**
   - **System roots:** `/System`, `/usr`, `/bin`, `/sbin`, `/Library/Apple`, `/private/var/db`,
     `/private/var/vm`, `/Applications`.
   - **Critical user data:** `~/Documents`, `~/Desktop`, `~/Pictures`, `~/Movies`, `~/Music`,
     `~/.ssh`, `~/.gnupg`, `~/.aws`, `~/.kube`, `~/Library/Keychains`, `~/Library/Messages`,
     `~/Library/Application Support/MobileSync`.
   - **Sensitive browser/app files:** `Cookies`, `Login Data`, `Web Data`, `Local Storage`,
     `IndexedDB`, `Bookmarks.plist`, `History.db`, `chat.db`, `.keychain-db`.
   - **Parent roots** such as `~`, `~/Library`, `~/Library/Caches`, and `~/Downloads` can never be
     deleted directly — only verified children inside an authorized scan root.

3. **Symlink & TOCTOU protection**
   Traversal is physical, never logical. Immediately before deleting anything, `CleanupApplier`
   re-runs `SafetyPolicy.validateDeletionCandidate(url:authorizedRoot:)` to reject symlinks,
   path-traversal changes, and targets that escaped their authorized root after the scan.

4. **Running-app conflict guard**
   `RunningAppInspector` cross-references `NSWorkspace.shared.runningApplications`. Active-app
   caches are flagged, unselected by default, and skipped during Apply unless you override the
   option.

5. **Trash-first, dry-run, and local audit**
   Deletion defaults to `FileManager.trashItem`. Every apply (including dry-runs) is logged locally
   to `audit-log.json`; lifetime totals live in `lifetime-stats.json` and survive log clearing.

6. **Least-privilege elevation**
   User caches require no admin rights. macOS administrator authentication is requested **only** if
   you explicitly select Time Machine local snapshots, and the `tmutil` token is regex-validated
   before use.

The rules live in [`SafetyPolicy.swift`](Sources/CleanThyMacCore/Safety/SafetyPolicy.swift) and
[`CleanupApplier.swift`](Sources/CleanThyMacCore/Execution/CleanupApplier.swift) — read them, they
are short and covered by tests.

---

## Architecture

```mermaid
flowchart LR
    UI["SwiftUI + AppKit UI<br/>@MainActor state machine"] --> CORE

    subgraph CORE["CleanThyMacCore — testable library"]
        direction LR
        SC["Scanners<br/>Developer · System · Caches · Installers"]
        SZ["APFS block sizer<br/>fts_open / st_blocks"]
        SP["SafetyPolicy<br/>denylist · symlink · TOCTOU"]
        AP["CleanupApplier<br/>Trash / Permanent / tmutil"]
        AL["AuditLogger<br/>local JSON"]
        SC --> SZ --> SP --> AP --> AL
    end
```

```text
Package.swift
├── Sources/CleanThyMacCore/
│   ├── Models/CleanupModels.swift          # ScanItem, RiskLevel, ScanReport, LifetimeImpactStats
│   ├── Safety/
│   │   ├── SafetyPolicy.swift              # Protected roots, parent guard, TOCTOU validation
│   │   └── RunningAppInspector.swift       # Running + installed app inventory
│   ├── Utils/APFSSizer.swift               # Physical block sizing via Darwin fts_open
│   ├── Scanners/
│   │   ├── ScannerProtocol.swift           # Bounded concurrent directory mapper
│   │   ├── DeveloperToolchainScanner.swift
│   │   ├── HiddenSystemHogsScanner.swift
│   │   ├── BrowserAndAppCachesScanner.swift
│   │   ├── StaleInstallersScanner.swift
│   │   └── ScanCoordinator.swift           # Concurrent scans + 60 ms progress coalescer
│   └── Execution/
│       ├── CleanupApplier.swift            # TOCTOU-checked Trash / Permanent / snapshot execution
│       ├── PrivilegeRunner.swift           # Validated tmutil elevation
│       └── AuditLogger.swift               # audit-log.json & lifetime-stats.json
├── Sources/CleanThyMac/                    # Native SwiftUI + AppKit UI
├── Sources/CleanThyMacTests/               # Swift Testing suite (11 tests)
├── Resources/Info.plist
├── docs/                                   # Design plan, walkthrough, README assets
└── scripts/
    ├── build_app.sh                        # Release build, .icns packaging, strip, codesign
    ├── test.sh                             # Test runner with Command Line Tools shim
    └── generate_icon.swift                 # CoreGraphics 1024×1024 squircle icon
```

### Build & test

```bash
./scripts/test.sh          # 11 unit & integration tests
./scripts/build_app.sh     # package dist/CleanThyMac.app
```

The suite covers protected paths, symlink/TOCTOU swaps, APFS sizing, all four scanners, cookie/login
exclusion, review gating, dry-run/permanent deletion, audit persistence, and lifetime-stat
aggregation.

> **Command Line Tools note:** Apple's CLT occasionally ships duplicate `module.modulemap` files.
> `scripts/test.sh` and `scripts/build_app.sh` detect this and transparently apply a temporary shim.
> With a full Xcode toolchain, plain `swift test` and `swift build` work directly.

---

## Permissions & privacy

- **Full Disk Access is optional.** It lets the app see Mail attachments and protected containers.
  Without it, those paths are skipped gracefully and a banner points you to the right settings pane.
- **Admin authentication is optional and narrowly scoped.** It is used only for deleting Time
  Machine local snapshots you selected yourself.
- **Nothing leaves your Mac.** There is no networking code, analytics, account, or update checker.
- **Audit data is local.** Delete `~/Library/Application Support/CleanThyMac/` to reset history.

## FAQ

<details>
<summary><b>Can CleanThyMac delete something I need?</b></summary>

Not without your approval. Scanning is read-only, risky items are unselected, running-app caches
are skipped by default, and the default action is Move to Trash — so a mistake is recoverable.
</details>

<details>
<summary><b>How is this different from CleanMyMac or a shell script?</b></summary>

It is open source, ~2 MB, dependency-free, and built around an inspectable safety policy rather than
a black box. Unlike a shell one-liner, it understands running apps, APFS allocated size, TOCTOU
attacks, and Time Machine snapshots.
</details>

<details>
<summary><b>Why does macOS warn about the developer on first launch?</b></summary>

The app is ad-hoc signed, not notarized with a paid Apple Developer account. Use
**System Settings → Privacy & Security → Open Anyway**, or clear the quarantine flag as shown above.
</details>

<details>
<summary><b>Does it work on Intel Macs?</b></summary>

The pre-built release is `arm64`. The source builds for the host architecture, so Intel users can
run `./scripts/build_app.sh` to produce an `x86_64` bundle.
</details>

<details>
<summary><b>Where are my files moved?</b></summary>

To the macOS Trash, unless you explicitly choose permanent deletion. Use Finder's **Put Back** to
restore them.
</details>

---

## Contributing

Contributions are welcome — especially new scanner coverage, additional tests, and UI polish.

1. Fork the repo and create a branch.
2. Run `./scripts/test.sh` before and after your change.
3. Add tests for any new scanner or safety behavior.
4. Keep the app native, offline, and dependency-free.
5. Open a pull request describing the behavior change and its risk tier.

If you use an AI coding agent, point it at [`AGENTS.md`](AGENTS.md) first — it documents the
architecture, commands, and non-negotiable safety invariants.

Ideas that would make good first issues: signed/notarized release pipeline, menu-bar quick scan,
localization, and screenshot/UI tests.

## License

[MIT](LICENSE) © 2026 CleanThyMac contributors.

---

<div align="center">
  <b>If CleanThyMac reclaimed a few gigabytes for you, a ⭐ helps other Mac users find it.</b>
  <br><br>
  <sub>Built with Swift 6, SwiftUI, AppKit, and Swift Charts. No Electron was harmed.</sub>
</div>
