import Foundation

public final class CleanupApplier: Sendable {
    private let safetyPolicy: SafetyPolicy
    private let appInspector: any AppEnvironmentInspecting
    private let snapshotDeleter: any SnapshotDeleting
    private let auditLogger: AuditLogger

    public init(
        safetyPolicy: SafetyPolicy = SafetyPolicy(),
        appInspector: any AppEnvironmentInspecting = SystemAppEnvironmentInspector(),
        snapshotDeleter: any SnapshotDeleting = AppleScriptSnapshotDeleter(),
        auditLogger: AuditLogger = AuditLogger()
    ) {
        self.safetyPolicy = safetyPolicy
        self.appInspector = appInspector
        self.snapshotDeleter = snapshotDeleter
        self.auditLogger = auditLogger
    }

    public func apply(
        items: [ScanItem],
        deletionMode: DeletionMode,
        dryRun: Bool,
        skipRunningApps: Bool = true,
        onProgress: @escaping @Sendable (CleanupProgressUpdate) -> Void
    ) async -> CleanupOutcome {
        let total = items.count
        var results: [CleanupItemResult] = []
        var reclaimedSoFar: UInt64 = 0
        let inventory = appInspector.currentInventory()
        let fm = FileManager.default

        for (index, item) in items.enumerated() {
            onProgress(
                CleanupProgressUpdate(
                    currentTitle: item.title,
                    completedCount: index,
                    totalCount: total,
                    reclaimedBytesSoFar: reclaimedSoFar
                )
            )

            let result: CleanupItemResult
            switch item.kind {
            case .timeMachineSnapshot:
                result = await applySnapshotItem(item, dryRun: dryRun)
            case .directory, .file:
                result = applyFileSystemItem(
                    item,
                    deletionMode: deletionMode,
                    dryRun: dryRun,
                    skipRunningApps: skipRunningApps,
                    inventory: inventory,
                    fm: fm
                )
            }

            if result.status.isSuccessOrDryRun {
                reclaimedSoFar += result.bytesReclaimed
            }
            results.append(result)
        }

        onProgress(
            CleanupProgressUpdate(
                currentTitle: "Completed",
                completedCount: total,
                totalCount: total,
                reclaimedBytesSoFar: reclaimedSoFar
            )
        )

        let outcome = CleanupOutcome(
            executedAt: Date(),
            dryRun: dryRun,
            deletionMode: deletionMode,
            results: results
        )

        let logEntry = AuditLogEntry(
            timestamp: outcome.executedAt,
            dryRun: outcome.dryRun,
            deletionMode: outcome.deletionMode,
            totalReclaimedBytes: outcome.totalReclaimedBytes,
            succeededCount: outcome.succeededCount,
            skippedCount: outcome.skippedCount,
            failedCount: outcome.failedCount,
            items: outcome.results
        )
        try? await auditLogger.append(logEntry)

        return outcome
    }

    private func applySnapshotItem(_ item: ScanItem, dryRun: Bool) async -> CleanupItemResult {
        guard let token = item.snapshotDateToken, SafetyPolicy.isSnapshotTokenValid(token) else {
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: "Snapshot",
                category: item.category,
                bytesReclaimed: 0,
                methodDescription: "tmutil",
                status: .skipped(reason: "Invalid snapshot identifier")
            )
        }

        if dryRun {
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: token,
                category: item.category,
                bytesReclaimed: item.sizeBytes,
                methodDescription: "Dry-Run (tmutil)",
                status: .dryRunSimulated
            )
        }

        do {
            try await snapshotDeleter.deleteLocalSnapshot(token: token)
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: token,
                category: item.category,
                bytesReclaimed: item.sizeBytes,
                methodDescription: "tmutil snapshot delete",
                status: .succeeded
            )
        } catch {
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: token,
                category: item.category,
                bytesReclaimed: 0,
                methodDescription: "tmutil snapshot delete",
                status: .failed(error: error.localizedDescription)
            )
        }
    }

    private func applyFileSystemItem(
        _ item: ScanItem,
        deletionMode: DeletionMode,
        dryRun: Bool,
        skipRunningApps: Bool,
        inventory: InstalledAppInventory,
        fm: FileManager
    ) -> CleanupItemResult {
        let methodDesc = dryRun
            ? "Dry-Run (\(deletionMode == .moveToTrash ? "Trash" : "Permanent"))"
            : (deletionMode == .moveToTrash ? "Moved to Trash" : "Deleted Permanently")

        guard let targetURL = item.path else {
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: "",
                category: item.category,
                bytesReclaimed: 0,
                methodDescription: methodDesc,
                status: .skipped(reason: "Missing path")
            )
        }

        // Re-validate immediately before applying (TOCTOU protection)
        let validation = safetyPolicy.validateDeletionCandidate(url: targetURL, authorizedRoot: item.authorizedRoot)
        let canonicalURL: URL
        switch validation {
        case .allowed(let validatedURL):
            canonicalURL = validatedURL
        case .blocked(let reason):
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: targetURL.path,
                category: item.category,
                bytesReclaimed: 0,
                methodDescription: methodDesc,
                status: .skipped(reason: "Safety blocked: \(reason)")
            )
        }

        guard fm.fileExists(atPath: canonicalURL.path) else {
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: canonicalURL.path,
                category: item.category,
                bytesReclaimed: 0,
                methodDescription: methodDesc,
                status: .skipped(reason: "Already removed")
            )
        }

        if skipRunningApps && inventory.isAppRunning(bundleIdentifier: item.bundleIdentifier, appName: item.appName) {
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: canonicalURL.path,
                category: item.category,
                bytesReclaimed: 0,
                methodDescription: methodDesc,
                status: .skipped(reason: "\(item.appName ?? "App") is currently running")
            )
        }

        if dryRun {
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: canonicalURL.path,
                category: item.category,
                bytesReclaimed: item.sizeBytes,
                methodDescription: methodDesc,
                status: .dryRunSimulated
            )
        }

        do {
            switch deletionMode {
            case .moveToTrash:
                var trashedURL: NSURL?
                try fm.trashItem(at: canonicalURL, resultingItemURL: &trashedURL)
            case .permanentDelete:
                try fm.removeItem(at: canonicalURL)
            }

            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: canonicalURL.path,
                category: item.category,
                bytesReclaimed: item.sizeBytes,
                methodDescription: methodDesc,
                status: .succeeded
            )
        } catch {
            return CleanupItemResult(
                id: item.id,
                title: item.title,
                targetDescription: canonicalURL.path,
                category: item.category,
                bytesReclaimed: 0,
                methodDescription: methodDesc,
                status: .failed(error: error.localizedDescription)
            )
        }
    }
}
