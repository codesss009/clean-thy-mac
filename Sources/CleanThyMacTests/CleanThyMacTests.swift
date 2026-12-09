import CleanThyMacCore
import Foundation
import Testing

private struct MockAppInspector: AppEnvironmentInspecting {
    let inventory: InstalledAppInventory

    func currentInventory() -> InstalledAppInventory {
        inventory
    }
}

private struct MockSnapshotDeleter: SnapshotDeleting {
    let shouldFail: Bool
    func deleteLocalSnapshot(token: String) async throws {
        if shouldFail {
            throw PrivilegeError.userCancelledOrFailed("Mock failure")
        }
    }
}

private func makeTempDirectory(prefix: String = "CleanThyMacTest") throws -> URL {
    let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    return base
}

private func writeDummyFile(at url: URL, size: Int = 4096, modifiedDaysAgo: Int = 0) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = Data(repeating: 0xAB, count: size)
    try data.write(to: url)
    if modifiedDaysAgo != 0 {
        let date = Date().addingTimeInterval(TimeInterval(-modifiedDaysAgo * 86_400))
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}

@Suite("SafetyPolicy Guardrail Tests")
struct SafetyPolicyTests {
    @Test("Blocks system roots, critical user directories, and sensitive components")
    func blocksProtectedPaths() throws {
        let home = try makeTempDirectory(prefix: "HomeGuard")
        defer { try? FileManager.default.removeItem(at: home) }

        let policy = SafetyPolicy(homeDirectory: home)
        let cachesRoot = home.appendingPathComponent("Library/Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: cachesRoot, withIntermediateDirectories: true)

        // System roots
        #expect(!policy.validateDeletionCandidate(url: URL(fileURLWithPath: "/System/Library"), authorizedRoot: URL(fileURLWithPath: "/System")).isAllowed)
        #expect(!policy.validateDeletionCandidate(url: URL(fileURLWithPath: "/usr/bin"), authorizedRoot: URL(fileURLWithPath: "/usr")).isAllowed)

        // User critical directories
        for rel in ["Documents/notes.txt", "Desktop/file.png", ".ssh/id_ed25519", "Library/Keychains/login.keychain-db", "Library/Messages/chat.db"] {
            let candidate = home.appendingPathComponent(rel)
            #expect(!policy.validateDeletionCandidate(url: candidate, authorizedRoot: home).isAllowed)
        }

        // Top-level parent roots cannot be deleted directly
        #expect(!policy.validateDeletionCandidate(url: home, authorizedRoot: home.deletingLastPathComponent()).isAllowed)
        #expect(!policy.validateDeletionCandidate(url: cachesRoot, authorizedRoot: home.appendingPathComponent("Library")).isAllowed)

        // Sensitive browser components inside an otherwise allowed root
        let cookiesFile = home.appendingPathComponent("Library/Application Support/Google/Chrome/Default/Cookies")
        let chromeDefault = home.appendingPathComponent("Library/Application Support/Google/Chrome/Default")
        #expect(!policy.validateDeletionCandidate(url: cookiesFile, authorizedRoot: chromeDefault).isAllowed)
    }

    @Test("Blocks symlinks and symlink escapes outside authorized root")
    func blocksSymlinksAndEscapes() throws {
        let home = try makeTempDirectory(prefix: "SymlinkGuard")
        defer { try? FileManager.default.removeItem(at: home) }

        let policy = SafetyPolicy(homeDirectory: home)
        let cachesRoot = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let secretDir = home.appendingPathComponent(".ssh", isDirectory: true)
        try FileManager.default.createDirectory(at: cachesRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secretDir, withIntermediateDirectories: true)

        let symlinkCandidate = cachesRoot.appendingPathComponent("evil-link")
        try FileManager.default.createSymbolicLink(at: symlinkCandidate, withDestinationURL: secretDir)

        let validation = policy.validateDeletionCandidate(url: symlinkCandidate, authorizedRoot: cachesRoot)
        #expect(!validation.isAllowed)

        // Valid child inside authorized root passes
        let safeChild = cachesRoot.appendingPathComponent("com.example.AppCache", isDirectory: true)
        try FileManager.default.createDirectory(at: safeChild, withIntermediateDirectories: true)
        #expect(policy.validateDeletionCandidate(url: safeChild, authorizedRoot: cachesRoot).isAllowed)
    }

    @Test("Validates Time Machine snapshot tokens strictly")
    func validatesSnapshotTokens() {
        #expect(SafetyPolicy.isSnapshotTokenValid("2026-12-09-101530"))
        #expect(!SafetyPolicy.isSnapshotTokenValid("2026-12-09-101530; rm -rf /"))
        #expect(!SafetyPolicy.isSnapshotTokenValid("invalid"))
    }
}

@Suite("APFSSizer Tests")
struct APFSSizerTests {
    @Test("Measures directory bytes and ignores symlinks")
    func measuresWithoutFollowingSymlinks() throws {
        let root = try makeTempDirectory(prefix: "SizerTest")
        defer { try? FileManager.default.removeItem(at: root) }

        let targetDir = root.appendingPathComponent("Cache", isDirectory: true)
        let externalFile = root.appendingPathComponent("ExternalBigFile.bin")
        try writeDummyFile(at: targetDir.appendingPathComponent("a.bin"), size: 16_384)
        try writeDummyFile(at: externalFile, size: 500_000)
        try FileManager.default.createSymbolicLink(
            at: targetDir.appendingPathComponent("escape.bin"),
            withDestinationURL: externalFile
        )

        let info = APFSSizer.measure(url: targetDir)
        #expect(info.sizeBytes > 0)
        #expect(info.sizeBytes < 200_000)
    }
}

@Suite("Hidden Bloat Scanner Tests")
struct ScannerTests {
    @Test("Parses tmutil local snapshot tokens")
    func parsesSnapshots() {
        let sample = """
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-08-190012.local
        com.apple.TimeMachine.2026-12-09-091544.local
        garbage line
        """
        let tokens = TimeMachineSnapshotParser.parseSnapshotTokens(from: sample)
        #expect(tokens == ["2026-12-09-091544", "2026-12-08-190012"])
    }

    @Test("DeveloperToolchainScanner detects DerivedData and flags running Xcode")
    func developerScannerFlagsRunningXcode() async throws {
        let home = try makeTempDirectory(prefix: "DevScan")
        defer { try? FileManager.default.removeItem(at: home) }

        try writeDummyFile(at: home.appendingPathComponent("Library/Developer/Xcode/DerivedData/MyApp-abc/Build/out.o"), size: 8192)
        try writeDummyFile(at: home.appendingPathComponent("Library/Caches/Homebrew/downloads/pkg.tar.gz"), size: 8192)

        let inventory = InstalledAppInventory(
            bundleIdentifiers: ["com.apple.dt.xcode"],
            normalizedAppNames: ["xcode"],
            runningBundleIdentifiers: ["com.apple.dt.xcode"],
            runningAppNames: ["xcode"]
        )
        let context = ScanContext(
            homeDirectory: home,
            inventory: inventory,
            minimumItemSizeBytes: 1,
            enableSystemSnapshotTool: false
        )

        let output = await DeveloperToolchainScanner().scan(context: context) { _ in }
        let derived = output.items.first { $0.title.contains("DerivedData") }
        let brew = output.items.first { $0.title.contains("Homebrew") }

        #expect(derived != nil)
        #expect(derived?.isRunningAppConflict == true)
        #expect(derived?.isSelected == false)

        #expect(brew != nil)
        #expect(brew?.isRunningAppConflict == false)
        #expect(brew?.isSelected == true)
    }

    @Test("HiddenSystemHogsScanner detects old orphaned app leftovers while protecting installed and Apple apps")
    func orphanDetectionRespectsInstalledAndAge() async throws {
        let home = try makeTempDirectory(prefix: "OrphanScan")
        defer { try? FileManager.default.removeItem(at: home) }

        // Old uninstalled app leftover (45 days old) -> should surface as caution, unselected
        let oldAppDir = home.appendingPathComponent("Library/Application Support/OldUninstalledApp", isDirectory: true)
        try writeDummyFile(at: oldAppDir.appendingPathComponent("data.bin"), size: 8192, modifiedDaysAgo: 45)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(TimeInterval(-45 * 86_400))],
            ofItemAtPath: oldAppDir.path
        )

        // Installed app support (45 days old) -> should NOT be flagged
        let installedAppDir = home.appendingPathComponent("Library/Application Support/InstalledApp", isDirectory: true)
        try writeDummyFile(at: installedAppDir.appendingPathComponent("data.bin"), size: 8192, modifiedDaysAgo: 45)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(TimeInterval(-45 * 86_400))],
            ofItemAtPath: installedAppDir.path
        )
        // Recent unknown folder (5 days old) -> should NOT be flagged
        try writeDummyFile(
            at: home.appendingPathComponent("Library/Application Support/RecentCLI/cache.bin"),
            size: 8192,
            modifiedDaysAgo: 5
        )

        let inventory = InstalledAppInventory(
            bundleIdentifiers: ["com.vendor.installedapp"],
            normalizedAppNames: ["installedapp"],
            runningBundleIdentifiers: [],
            runningAppNames: []
        )
        let context = ScanContext(
            homeDirectory: home,
            inventory: inventory,
            minimumItemSizeBytes: 1,
            enableSystemSnapshotTool: false
        )

        let output = await HiddenSystemHogsScanner().scan(context: context) { _ in }
        let titles = output.items.map(\.title)
        #expect(titles.contains("OldUninstalledApp"))
        #expect(!titles.contains("InstalledApp"))
        #expect(!titles.contains("RecentCLI"))
        let orphan = output.items.first { $0.title == "OldUninstalledApp" }
        #expect(orphan?.risk == .caution)
        #expect(orphan?.isSelected == false)
    }

    @Test("BrowserAndAppCachesScanner targets regenerable caches and excludes Cookies and Login Data")
    func browserScannerProtectsLoginsAndCookies() async throws {
        let home = try makeTempDirectory(prefix: "BrowserScan")
        defer { try? FileManager.default.removeItem(at: home) }

        try writeDummyFile(at: home.appendingPathComponent("Library/Caches/Google/Chrome/Default/Cache/data_0"), size: 8192)
        try writeDummyFile(at: home.appendingPathComponent("Library/Application Support/Google/Chrome/Default/Cookies"), size: 8192)
        try writeDummyFile(at: home.appendingPathComponent("Library/Application Support/Google/Chrome/Default/Login Data"), size: 8192)
        try writeDummyFile(at: home.appendingPathComponent("Library/Application Support/Code/GPUCache/index"), size: 8192)

        let inventory = InstalledAppInventory(
            bundleIdentifiers: [],
            normalizedAppNames: [],
            runningBundleIdentifiers: [],
            runningAppNames: []
        )
        let context = ScanContext(
            homeDirectory: home,
            inventory: inventory,
            minimumItemSizeBytes: 1,
            enableSystemSnapshotTool: false
        )

        let output = await BrowserAndAppCachesScanner().scan(context: context) { _ in }
        let paths = output.items.compactMap { $0.path?.path }
        #expect(paths.contains { $0.contains("Library/Caches/Google/Chrome") })
        #expect(paths.contains { $0.contains("Library/Application Support/Code/GPUCache") })
        #expect(!paths.contains { $0.contains("Cookies") })
        #expect(!paths.contains { $0.contains("Login Data") })
    }

    @Test("StaleInstallersScanner surfaces old DMGs as reviewRequired and unselected")
    func staleInstallersScan() async throws {
        let home = try makeTempDirectory(prefix: "DownloadScan")
        defer { try? FileManager.default.removeItem(at: home) }

        try writeDummyFile(at: home.appendingPathComponent("Downloads/OldInstaller.dmg"), size: 8192, modifiedDaysAgo: 20)
        try writeDummyFile(at: home.appendingPathComponent("Downloads/FreshInstaller.dmg"), size: 8192, modifiedDaysAgo: 2)

        let inventory = InstalledAppInventory(
            bundleIdentifiers: [],
            normalizedAppNames: [],
            runningBundleIdentifiers: [],
            runningAppNames: []
        )
        let context = ScanContext(
            homeDirectory: home,
            inventory: inventory,
            minimumItemSizeBytes: 1,
            enableSystemSnapshotTool: false
        )

        let output = await StaleInstallersScanner().scan(context: context) { _ in }
        #expect(output.items.count == 1)
        #expect(output.items.first?.title == "OldInstaller.dmg")
        #expect(output.items.first?.risk == .reviewRequired)
        #expect(output.items.first?.isSelected == false)
    }
}

@Suite("CleanupApplier & AuditLog Tests")
struct CleanupApplierTests {
    @Test("Dry-run preserves files, permanent delete removes approved files, and TOCTOU symlink swaps are blocked")
    func applyDryRunPermanentAndTOCTOU() async throws {
        let home = try makeTempDirectory(prefix: "ApplyTest")
        defer { try? FileManager.default.removeItem(at: home) }

        let cachesRoot = home.appendingPathComponent("Library/Caches", isDirectory: true)
        let safeCacheDir = cachesRoot.appendingPathComponent("com.test.SafeCache", isDirectory: true)
        let swappedSymlink = cachesRoot.appendingPathComponent("com.test.Swapped", isDirectory: true)
        let secretTarget = home.appendingPathComponent(".ssh", isDirectory: true)

        try writeDummyFile(at: safeCacheDir.appendingPathComponent("item.dat"), size: 8192)
        try FileManager.default.createDirectory(at: secretTarget, withIntermediateDirectories: true)
        try writeDummyFile(at: secretTarget.appendingPathComponent("id_rsa"), size: 4096)

        // Simulate TOCTOU: item was scanned before becoming a symlink to ~/.ssh
        try FileManager.default.createSymbolicLink(at: swappedSymlink, withDestinationURL: secretTarget)

        let items = [
            ScanItem(
                title: "SafeCache",
                subtitle: "Test Cache",
                path: safeCacheDir,
                authorizedRoot: cachesRoot,
                kind: .directory,
                category: .browserAndAppCaches,
                risk: .safe,
                sizeBytes: 8192,
                isSelected: true,
                rationale: "Test"
            ),
            ScanItem(
                title: "SwappedSymlink",
                subtitle: "TOCTOU target",
                path: swappedSymlink,
                authorizedRoot: cachesRoot,
                kind: .directory,
                category: .browserAndAppCaches,
                risk: .safe,
                sizeBytes: 4096,
                isSelected: true,
                rationale: "Test"
            )
        ]

        let auditURL = home.appendingPathComponent("audit.json")
        let logger = AuditLogger(fileURL: auditURL)
        let applier = CleanupApplier(
            safetyPolicy: SafetyPolicy(homeDirectory: home),
            appInspector: MockAppInspector(inventory: InstalledAppInventory(bundleIdentifiers: [], normalizedAppNames: [], runningBundleIdentifiers: [], runningAppNames: [])),
            snapshotDeleter: MockSnapshotDeleter(shouldFail: false),
            auditLogger: logger
        )

        // 1. Dry-run keeps safeCacheDir intact
        let dryOutcome = await applier.apply(items: items, deletionMode: .permanentDelete, dryRun: true) { _ in }
        #expect(dryOutcome.succeededCount == 1)
        #expect(dryOutcome.skippedCount == 1)
        #expect(FileManager.default.fileExists(atPath: safeCacheDir.path))
        #expect(FileManager.default.fileExists(atPath: secretTarget.appendingPathComponent("id_rsa").path))

        // 2. Real permanent delete removes safeCacheDir, blocks swappedSymlink, and preserves ~/.ssh
        let realOutcome = await applier.apply(items: items, deletionMode: .permanentDelete, dryRun: false) { _ in }
        #expect(realOutcome.succeededCount == 1)
        #expect(realOutcome.skippedCount == 1)
        #expect(!FileManager.default.fileExists(atPath: safeCacheDir.path))
        #expect(FileManager.default.fileExists(atPath: secretTarget.appendingPathComponent("id_rsa").path))

        let entries = await logger.loadEntries()
        #expect(entries.count == 2)
        #expect(entries.first?.dryRun == false)

        // 3. Lifetime stats count only the real run (8192 bytes) and exclude the dry-run
        let statsAfterReal = await logger.loadLifetimeStats()
        #expect(statsAfterReal.totalReclaimedBytes == 8192)
        #expect(statsAfterReal.completedRunsCount == 1)
        #expect(statsAfterReal.totalItemsCleaned == 1)
        #expect(statsAfterReal.bytesByCategory[.browserAndAppCaches] == 8192)

        // 4. Clearing verbose audit log preserves lifetime reclaimed totals
        try await logger.clearAll()
        #expect((await logger.loadEntries()).isEmpty)
        let statsAfterClear = await logger.loadLifetimeStats()
        #expect(statsAfterClear.totalReclaimedBytes == 8192)
        #expect(statsAfterClear.completedRunsCount == 1)
    }

    @Test("LifetimeImpactStats aggregates categories and excludes dry runs")
    func lifetimeStatsAggregationAndBackfill() async throws {
        let dir = try makeTempDirectory(prefix: "LifetimeStats")
        defer { try? FileManager.default.removeItem(at: dir) }

        let auditURL = dir.appendingPathComponent("audit-log.json")
        let logger = AuditLogger(fileURL: auditURL)

        let devItem = CleanupItemResult(
            id: UUID(),
            title: "DerivedData",
            targetDescription: "/tmp/dd",
            category: .developerToolchain,
            bytesReclaimed: 10_000,
            methodDescription: "Moved to Trash",
            status: .succeeded
        )
        let dryItem = CleanupItemResult(
            id: UUID(),
            title: "Simulated",
            targetDescription: "/tmp/sim",
            category: .staleInstallers,
            bytesReclaimed: 50_000,
            methodDescription: "Dry-Run",
            status: .dryRunSimulated
        )
        let skippedItem = CleanupItemResult(
            id: UUID(),
            title: "RunningApp",
            targetDescription: "/tmp/run",
            category: .browserAndAppCaches,
            bytesReclaimed: 0,
            methodDescription: "Skipped",
            status: .skipped(reason: "App running")
        )

        try await logger.append(
            AuditLogEntry(
                timestamp: Date(timeIntervalSince1970: 1_000),
                dryRun: true,
                deletionMode: .moveToTrash,
                totalReclaimedBytes: 50_000,
                succeededCount: 1,
                skippedCount: 0,
                failedCount: 0,
                items: [dryItem]
            )
        )
        try await logger.append(
            AuditLogEntry(
                timestamp: Date(timeIntervalSince1970: 2_000),
                dryRun: false,
                deletionMode: .moveToTrash,
                totalReclaimedBytes: 10_000,
                succeededCount: 1,
                skippedCount: 1,
                failedCount: 0,
                items: [devItem, skippedItem]
            )
        )

        let stats = await logger.loadLifetimeStats()
        #expect(stats.totalReclaimedBytes == 10_000)
        #expect(stats.completedRunsCount == 1)
        #expect(stats.totalItemsCleaned == 1)
        #expect(stats.bytesByCategory[.developerToolchain] == 10_000)
        #expect(stats.bytesByCategory[.staleInstallers] == nil)
        #expect(stats.lastCleanedAt == Date(timeIntervalSince1970: 2_000))
    }
}
