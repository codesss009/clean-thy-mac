import AppKit
import CleanThyMacCore
import Foundation
import Observation

public enum AppPhase: Sendable {
    case idle
    case scanning
    case presenting
    case applying
    case completed
}

public enum SidebarDestination: Hashable, Sendable {
    case overview
    case category(BloatCategory)
    case history
}

public enum ItemSortOrder: String, CaseIterable, Identifiable, Sendable {
    case sizeDescending = "Largest First"
    case riskAscending = "Safest First"
    case nameAscending = "Name (A–Z)"

    public var id: String { rawValue }
}

@Observable
@MainActor
public final class CleanerViewModel {
    public var phase: AppPhase = .idle
    public var selectedDestination: SidebarDestination = .overview
    public var diskOverview: DiskVolumeOverview = DiskVolumeInspector.currentOverview()

    public var scanProgress: ScanProgressUpdate?
    public var scanReport: ScanReport?

    public var searchQuery: String = ""
    public var sortOrder: ItemSortOrder = .sizeDescending
    public var showSelectedOnly: Bool = false

    public var showingApproveSheet: Bool = false
    public var deletionMode: DeletionMode = .moveToTrash
    public var dryRunMode: Bool = false
    public var skipRunningApps: Bool = true

    public var cleanupProgress: CleanupProgressUpdate?
    public var cleanupOutcome: CleanupOutcome?
    public var auditHistory: [AuditLogEntry] = []
    public var lifetimeStats: LifetimeImpactStats = LifetimeImpactStats()

    private let coordinator: ScanCoordinator
    private let applier: CleanupApplier
    private let auditLogger: AuditLogger
    private var activeScanTask: Task<Void, Never>?

    public init(
        coordinator: ScanCoordinator = ScanCoordinator(),
        applier: CleanupApplier = CleanupApplier(),
        auditLogger: AuditLogger = AuditLogger()
    ) {
        self.coordinator = coordinator
        self.applier = applier
        self.auditLogger = auditLogger
        Task {
            await loadAuditHistory()
        }
    }

    public func refreshDiskOverview() {
        diskOverview = DiskVolumeInspector.currentOverview()
    }

    public func startScan() {
        activeScanTask?.cancel()
        phase = .scanning
        selectedDestination = .overview
        cleanupOutcome = nil
        scanProgress = ScanProgressUpdate(
            currentCategory: nil,
            currentLabel: "Preparing safe scan…",
            discoveredBytes: 0,
            discoveredItemCount: 0,
            completedCategories: 0,
            totalCategories: BloatCategory.allCases.count
        )

        activeScanTask = Task {
            let report = await coordinator.runScan { [weak self] update in
                Task { @MainActor in
                    guard let self, self.phase == .scanning else { return }
                    self.scanProgress = update
                }
            }

            guard !Task.isCancelled else { return }
            self.scanReport = report
            self.diskOverview = report.diskOverview
            self.phase = .presenting
        }
    }

    public func cancelScan() {
        activeScanTask?.cancel()
        activeScanTask = nil
        phase = scanReport == nil ? .idle : .presenting
    }

    public func toggleSelection(for itemID: UUID) {
        guard var report = scanReport,
              let index = report.items.firstIndex(where: { $0.id == itemID }) else { return }
        report.items[index].isSelected.toggle()
        scanReport = report
    }

    public func selectSafeOnly(in category: BloatCategory? = nil) {
        guard var report = scanReport else { return }
        for index in report.items.indices {
            if let category, report.items[index].category != category { continue }
            report.items[index].isSelected = report.items[index].isSafeAutoSelectable
        }
        scanReport = report
    }

    public func selectAll(in category: BloatCategory) {
        guard var report = scanReport else { return }
        for index in report.items.indices where report.items[index].category == category {
            report.items[index].isSelected = true
        }
        scanReport = report
    }

    public func deselectAll(in category: BloatCategory? = nil) {
        guard var report = scanReport else { return }
        for index in report.items.indices {
            if let category, report.items[index].category != category { continue }
            report.items[index].isSelected = false
        }
        scanReport = report
    }

    public func filteredItems(for category: BloatCategory) -> [ScanItem] {
        guard let report = scanReport else { return [] }
        var items = report.items(in: category)

        if showSelectedOnly {
            items = items.filter(\.isSelected)
        }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            items = items.filter {
                $0.title.lowercased().contains(query) ||
                $0.subtitle.lowercased().contains(query) ||
                ($0.path?.path.lowercased().contains(query) ?? false)
            }
        }

        switch sortOrder {
        case .sizeDescending:
            items.sort { $0.sizeBytes > $1.sizeBytes }
        case .riskAscending:
            items.sort {
                if $0.risk != $1.risk { return $0.risk < $1.risk }
                return $0.sizeBytes > $1.sizeBytes
            }
        case .nameAscending:
            items.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        return items
    }

    public func openApproveSheet() {
        guard let report = scanReport, !report.selectedItems.isEmpty else { return }
        showingApproveSheet = true
    }

    public func applyApprovedCleanup() {
        guard let report = scanReport else { return }
        let approved = report.selectedItems
        guard !approved.isEmpty else { return }

        showingApproveSheet = false
        phase = .applying
        selectedDestination = .overview
        cleanupProgress = CleanupProgressUpdate(
            currentTitle: approved.first?.title ?? "Preparing…",
            completedCount: 0,
            totalCount: approved.count,
            reclaimedBytesSoFar: 0
        )

        let mode = deletionMode
        let isDryRun = dryRunMode
        let skipRunning = skipRunningApps

        Task {
            let outcome = await applier.apply(
                items: approved,
                deletionMode: mode,
                dryRun: isDryRun,
                skipRunningApps: skipRunning
            ) { [weak self] update in
                Task { @MainActor in
                    self?.cleanupProgress = update
                }
            }

            // Remove successfully cleaned items (when not dry-run) from the active report
            if !isDryRun, var updatedReport = self.scanReport {
                let removedIDs = Set(outcome.results.compactMap { result -> UUID? in
                    if case .succeeded = result.status { return result.id }
                    return nil
                })
                updatedReport.items.removeAll { removedIDs.contains($0.id) }
                self.scanReport = updatedReport
            }

            self.cleanupOutcome = outcome
            self.diskOverview = DiskVolumeInspector.currentOverview()
            self.phase = .completed
            await self.loadAuditHistory()
        }
    }

    public func returnToScanResultsOrIdle() {
        cleanupOutcome = nil
        if let report = scanReport, !report.items.isEmpty {
            phase = .presenting
        } else {
            scanReport = nil
            phase = .idle
        }
        refreshDiskOverview()
    }

    public func loadAuditHistory() async {
        auditHistory = await auditLogger.loadEntries()
        lifetimeStats = await auditLogger.loadLifetimeStats()
    }

    public func clearAuditHistory() {
        Task {
            try? await auditLogger.clearAll()
            auditHistory = []
            lifetimeStats = await auditLogger.loadLifetimeStats()
        }
    }

    public func revealInFinder(_ item: ScanItem) {
        guard let url = item.path else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openTrash() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash", isDirectory: true)
        NSWorkspace.shared.open(trashURL)
    }
}
