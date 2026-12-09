import Foundation
import os

private final class ProgressCoalescer: Sendable {
    private struct State: Sendable {
        var lastEmitNanos: UInt64 = 0
        var discoveredBytes: UInt64 = 0
        var discoveredItemCount: Int = 0
        var completedCategories: Int = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let totalCategories: Int
    private let minIntervalNanos: UInt64 = 60_000_000

    init(totalCategories: Int) {
        self.totalCategories = totalCategories
    }

    func emitLabel(
        category: BloatCategory,
        label: String,
        onProgress: @Sendable (ScanProgressUpdate) -> Void
    ) {
        let now = DispatchTime.now().uptimeNanoseconds
        let snapshot: State? = state.withLock { s in
            guard now &- s.lastEmitNanos >= minIntervalNanos else { return nil }
            s.lastEmitNanos = now
            return s
        }
        guard let snapshot else { return }
        onProgress(
            ScanProgressUpdate(
                currentCategory: category,
                currentLabel: label,
                discoveredBytes: snapshot.discoveredBytes,
                discoveredItemCount: snapshot.discoveredItemCount,
                completedCategories: snapshot.completedCategories,
                totalCategories: totalCategories
            )
        )
    }

    func recordCategoryCompletion(
        category: BloatCategory,
        addedBytes: UInt64,
        addedCount: Int,
        onProgress: @Sendable (ScanProgressUpdate) -> Void
    ) {
        let snapshot = state.withLock { s -> State in
            s.discoveredBytes &+= addedBytes
            s.discoveredItemCount += addedCount
            s.completedCategories += 1
            s.lastEmitNanos = DispatchTime.now().uptimeNanoseconds
            return s
        }
        onProgress(
            ScanProgressUpdate(
                currentCategory: category,
                currentLabel: "Finished \(category.displayName)",
                discoveredBytes: snapshot.discoveredBytes,
                discoveredItemCount: snapshot.discoveredItemCount,
                completedCategories: snapshot.completedCategories,
                totalCategories: totalCategories
            )
        )
    }
}

public final class ScanCoordinator: Sendable {
    private let scanners: [any BloatScanner]
    private let appInspector: any AppEnvironmentInspecting
    private let homeDirectory: URL
    private let minimumItemSizeBytes: UInt64
    private let enableSystemSnapshotTool: Bool

    public init(
        scanners: [any BloatScanner]? = nil,
        appInspector: any AppEnvironmentInspecting = SystemAppEnvironmentInspector(),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        minimumItemSizeBytes: UInt64 = 512 * 1024,
        enableSystemSnapshotTool: Bool = true
    ) {
        self.scanners = scanners ?? [
            DeveloperToolchainScanner(),
            HiddenSystemHogsScanner(),
            BrowserAndAppCachesScanner(),
            StaleInstallersScanner()
        ]
        self.appInspector = appInspector
        self.homeDirectory = homeDirectory
        self.minimumItemSizeBytes = minimumItemSizeBytes
        self.enableSystemSnapshotTool = enableSystemSnapshotTool
    }

    public func runScan(
        onProgress: @escaping @Sendable (ScanProgressUpdate) -> Void
    ) async -> ScanReport {
        let start = Date()
        let inventory = appInspector.currentInventory()
        let context = ScanContext(
            homeDirectory: homeDirectory,
            inventory: inventory,
            referenceDate: start,
            minimumItemSizeBytes: minimumItemSizeBytes,
            enableSystemSnapshotTool: enableSystemSnapshotTool
        )

        let totalCategories = scanners.count
        let coalescer = ProgressCoalescer(totalCategories: totalCategories)
        var allItems: [ScanItem] = []
        var restrictedPaths: [String] = []

        await withTaskGroup(of: (BloatCategory, ScannerOutput).self) { group in
            for scanner in scanners {
                group.addTask {
                    let output = await scanner.scan(context: context) { message in
                        coalescer.emitLabel(category: scanner.category, label: message, onProgress: onProgress)
                    }
                    return (scanner.category, output)
                }
            }

            for await (category, output) in group {
                allItems.append(contentsOf: output.items)
                restrictedPaths.append(contentsOf: output.restrictedPaths)
                let catBytes = output.items.reduce(0) { $0 + $1.sizeBytes }
                coalescer.recordCategoryCompletion(
                    category: category,
                    addedBytes: catBytes,
                    addedCount: output.items.count,
                    onProgress: onProgress
                )
            }
        }

        // Deduplicate by canonical path or snapshot token, keeping sorted by size descending
        var seenKeys = Set<String>()
        var deduplicated: [ScanItem] = []
        for item in allItems.sorted(by: { $0.sizeBytes > $1.sizeBytes }) {
            let key: String
            if let path = item.path {
                key = "path:\(path.resolvingSymlinksInPath().path)"
            } else if let token = item.snapshotDateToken {
                key = "snap:\(token)"
            } else {
                key = "id:\(item.id.uuidString)"
            }
            if seenKeys.insert(key).inserted {
                deduplicated.append(item)
            }
        }

        let hasFDA = checkFullDiskAccess(home: homeDirectory, encounteredRestricted: restrictedPaths)
        let permissionStatus = PermissionStatus(
            hasFullDiskAccess: hasFDA,
            restrictedPathsEncountered: Array(Set(restrictedPaths)).sorted()
        )

        let overview = DiskVolumeInspector.currentOverview()
        return ScanReport(
            scannedAt: start,
            durationSeconds: Date().timeIntervalSince(start),
            diskOverview: overview,
            permissionStatus: permissionStatus,
            items: deduplicated
        )
    }

    private func checkFullDiskAccess(home: URL, encounteredRestricted: [String]) -> Bool {
        if !encounteredRestricted.isEmpty {
            return false
        }
        let tccProtectedProbe = home.appendingPathComponent("Library/Mail", isDirectory: true)
        if FileManager.default.fileExists(atPath: tccProtectedProbe.path) {
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: tccProtectedProbe.path)
            } catch {
                return false
            }
        }
        return true
    }
}
