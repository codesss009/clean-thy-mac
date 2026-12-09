import Foundation

public enum BloatCategory: String, CaseIterable, Identifiable, Codable, Sendable, Hashable {
    case developerToolchain = "developer_toolchain"
    case hiddenSystemHogs = "hidden_system_hogs"
    case browserAndAppCaches = "browser_and_app_caches"
    case staleInstallers = "stale_installers"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .developerToolchain:
            return "Developer & Toolchain"
        case .hiddenSystemHogs:
            return "Hidden System Storage"
        case .browserAndAppCaches:
            return "Browsers & App Caches"
        case .staleInstallers:
            return "Forgotten Installers"
        }
    }

    public var subtitle: String {
        switch self {
        case .developerToolchain:
            return "Xcode DerivedData, Simulators, Homebrew, npm, Cargo, pip & VM caches"
        case .hiddenSystemHogs:
            return "Time Machine local snapshots, orphaned app leftovers, diagnostics & Mail downloads"
        case .browserAndAppCaches:
            return "Regenerable GPU/media caches for browsers & desktop apps (never cookies or logins)"
        case .staleInstallers:
            return "Old .dmg, .pkg, .iso installers and large archives in Downloads (review-only)"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .developerToolchain:
            return "hammer.fill"
        case .hiddenSystemHogs:
            return "internaldrive.fill"
        case .browserAndAppCaches:
            return "safari.fill"
        case .staleInstallers:
            return "shippingbox.fill"
        }
    }
}

public enum RiskLevel: Int, Comparable, Codable, Sendable, Hashable {
    case safe = 0
    case caution = 1
    case reviewRequired = 2

    public static func < (lhs: RiskLevel, rhs: RiskLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var label: String {
        switch self {
        case .safe:
            return "Safe"
        case .caution:
            return "Caution"
        case .reviewRequired:
            return "Review Required"
        }
    }
}

public enum ItemKind: String, Codable, Sendable, Hashable {
    case directory
    case file
    case timeMachineSnapshot
}

public enum DeletionMode: String, Codable, Sendable, Hashable, CaseIterable {
    case moveToTrash = "move_to_trash"
    case permanentDelete = "permanent_delete"

    public var title: String {
        switch self {
        case .moveToTrash:
            return "Move to Trash (Recommended)"
        case .permanentDelete:
            return "Delete Permanently"
        }
    }
}

public struct ScanItem: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let subtitle: String
    public let path: URL?
    public let authorizedRoot: URL?
    public let snapshotDateToken: String?
    public let kind: ItemKind
    public let category: BloatCategory
    public let risk: RiskLevel
    public let sizeBytes: UInt64
    public let modifiedDate: Date?
    public let bundleIdentifier: String?
    public let appName: String?
    public let isRunningAppConflict: Bool
    public let requiresAdmin: Bool
    public var isSelected: Bool
    public let rationale: String

    public init(
        id: UUID = UUID(),
        title: String,
        subtitle: String,
        path: URL?,
        authorizedRoot: URL?,
        snapshotDateToken: String? = nil,
        kind: ItemKind,
        category: BloatCategory,
        risk: RiskLevel,
        sizeBytes: UInt64,
        modifiedDate: Date? = nil,
        bundleIdentifier: String? = nil,
        appName: String? = nil,
        isRunningAppConflict: Bool = false,
        requiresAdmin: Bool = false,
        isSelected: Bool,
        rationale: String
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.path = path
        self.authorizedRoot = authorizedRoot
        self.snapshotDateToken = snapshotDateToken
        self.kind = kind
        self.category = category
        self.risk = risk
        self.sizeBytes = sizeBytes
        self.modifiedDate = modifiedDate
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.isRunningAppConflict = isRunningAppConflict
        self.requiresAdmin = requiresAdmin
        self.isSelected = isSelected
        self.rationale = rationale
    }

    public var isSafeAutoSelectable: Bool {
        risk == .safe && !isRunningAppConflict && !requiresAdmin
    }
}

public struct DiskVolumeOverview: Codable, Sendable, Hashable {
    public let volumeName: String
    public let totalBytes: UInt64
    public let availableImportantBytes: UInt64
    public let availableBasicBytes: UInt64

    public init(
        volumeName: String,
        totalBytes: UInt64,
        availableImportantBytes: UInt64,
        availableBasicBytes: UInt64
    ) {
        self.volumeName = volumeName
        self.totalBytes = totalBytes
        self.availableImportantBytes = availableImportantBytes
        self.availableBasicBytes = availableBasicBytes
    }

    public var usedBytes: UInt64 {
        totalBytes > availableBasicBytes ? totalBytes - availableBasicBytes : 0
    }

    public var purgeableEstimatedBytes: UInt64 {
        availableImportantBytes > availableBasicBytes ? availableImportantBytes - availableBasicBytes : 0
    }
}

public struct PermissionStatus: Codable, Sendable, Hashable {
    public let hasFullDiskAccess: Bool
    public let restrictedPathsEncountered: [String]

    public init(hasFullDiskAccess: Bool, restrictedPathsEncountered: [String]) {
        self.hasFullDiskAccess = hasFullDiskAccess
        self.restrictedPathsEncountered = restrictedPathsEncountered
    }
}

public struct ScanProgressUpdate: Sendable {
    public let currentCategory: BloatCategory?
    public let currentLabel: String
    public let discoveredBytes: UInt64
    public let discoveredItemCount: Int
    public let completedCategories: Int
    public let totalCategories: Int

    public init(
        currentCategory: BloatCategory?,
        currentLabel: String,
        discoveredBytes: UInt64,
        discoveredItemCount: Int,
        completedCategories: Int,
        totalCategories: Int
    ) {
        self.currentCategory = currentCategory
        self.currentLabel = currentLabel
        self.discoveredBytes = discoveredBytes
        self.discoveredItemCount = discoveredItemCount
        self.completedCategories = completedCategories
        self.totalCategories = totalCategories
    }
}

public struct ScanReport: Sendable {
    public let scannedAt: Date
    public let durationSeconds: TimeInterval
    public let diskOverview: DiskVolumeOverview
    public let permissionStatus: PermissionStatus
    public var items: [ScanItem]

    public init(
        scannedAt: Date,
        durationSeconds: TimeInterval,
        diskOverview: DiskVolumeOverview,
        permissionStatus: PermissionStatus,
        items: [ScanItem]
    ) {
        self.scannedAt = scannedAt
        self.durationSeconds = durationSeconds
        self.diskOverview = diskOverview
        self.permissionStatus = permissionStatus
        self.items = items
    }

    public var totalReclaimableBytes: UInt64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    public var selectedItems: [ScanItem] {
        items.filter(\.isSelected)
    }

    public var selectedBytes: UInt64 {
        selectedItems.reduce(0) { $0 + $1.sizeBytes }
    }

    public var selectedRequiresAdmin: Bool {
        selectedItems.contains(where: \.requiresAdmin)
    }

    public func items(in category: BloatCategory) -> [ScanItem] {
        items.filter { $0.category == category }
    }

    public func totalBytes(in category: BloatCategory) -> UInt64 {
        items(in: category).reduce(0) { $0 + $1.sizeBytes }
    }

    public func selectedBytes(in category: BloatCategory) -> UInt64 {
        items(in: category).filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }
}

public struct CleanupProgressUpdate: Sendable {
    public let currentTitle: String
    public let completedCount: Int
    public let totalCount: Int
    public let reclaimedBytesSoFar: UInt64

    public init(
        currentTitle: String,
        completedCount: Int,
        totalCount: Int,
        reclaimedBytesSoFar: UInt64
    ) {
        self.currentTitle = currentTitle
        self.completedCount = completedCount
        self.totalCount = totalCount
        self.reclaimedBytesSoFar = reclaimedBytesSoFar
    }
}

public enum CleanupItemStatus: Codable, Sendable, Hashable {
    case succeeded
    case dryRunSimulated
    case skipped(reason: String)
    case failed(error: String)

    public var isSuccessOrDryRun: Bool {
        switch self {
        case .succeeded, .dryRunSimulated:
            return true
        case .skipped, .failed:
            return false
        }
    }
}

public struct CleanupItemResult: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let title: String
    public let targetDescription: String
    public let category: BloatCategory
    public let bytesReclaimed: UInt64
    public let methodDescription: String
    public let status: CleanupItemStatus

    public init(
        id: UUID,
        title: String,
        targetDescription: String,
        category: BloatCategory,
        bytesReclaimed: UInt64,
        methodDescription: String,
        status: CleanupItemStatus
    ) {
        self.id = id
        self.title = title
        self.targetDescription = targetDescription
        self.category = category
        self.bytesReclaimed = bytesReclaimed
        self.methodDescription = methodDescription
        self.status = status
    }
}

public struct CleanupOutcome: Sendable {
    public let executedAt: Date
    public let dryRun: Bool
    public let deletionMode: DeletionMode
    public let results: [CleanupItemResult]

    public init(
        executedAt: Date,
        dryRun: Bool,
        deletionMode: DeletionMode,
        results: [CleanupItemResult]
    ) {
        self.executedAt = executedAt
        self.dryRun = dryRun
        self.deletionMode = deletionMode
        self.results = results
    }

    public var totalReclaimedBytes: UInt64 {
        results.reduce(0) { total, item in
            item.status.isSuccessOrDryRun ? total + item.bytesReclaimed : total
        }
    }

    public var succeededCount: Int {
        results.filter { $0.status.isSuccessOrDryRun }.count
    }

    public var skippedCount: Int {
        results.filter {
            if case .skipped = $0.status { return true }
            return false
        }.count
    }

    public var failedCount: Int {
        results.filter {
            if case .failed = $0.status { return true }
            return false
        }.count
    }
}

public struct AuditLogEntry: Identifiable, Codable, Sendable, Hashable {
    public let id: UUID
    public let timestamp: Date
    public let dryRun: Bool
    public let deletionMode: DeletionMode
    public let totalReclaimedBytes: UInt64
    public let succeededCount: Int
    public let skippedCount: Int
    public let failedCount: Int
    public let items: [CleanupItemResult]

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        dryRun: Bool,
        deletionMode: DeletionMode,
        totalReclaimedBytes: UInt64,
        succeededCount: Int,
        skippedCount: Int,
        failedCount: Int,
        items: [CleanupItemResult]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.dryRun = dryRun
        self.deletionMode = deletionMode
        self.totalReclaimedBytes = totalReclaimedBytes
        self.succeededCount = succeededCount
        self.skippedCount = skippedCount
        self.failedCount = failedCount
        self.items = items
    }
}

public struct LifetimeImpactStats: Codable, Sendable, Equatable {
    public var totalReclaimedBytes: UInt64
    public var completedRunsCount: Int
    public var totalItemsCleaned: Int
    public var bytesByCategory: [BloatCategory: UInt64]
    public var lastCleanedAt: Date?

    public init(
        totalReclaimedBytes: UInt64 = 0,
        completedRunsCount: Int = 0,
        totalItemsCleaned: Int = 0,
        bytesByCategory: [BloatCategory: UInt64] = [:],
        lastCleanedAt: Date? = nil
    ) {
        self.totalReclaimedBytes = totalReclaimedBytes
        self.completedRunsCount = completedRunsCount
        self.totalItemsCleaned = totalItemsCleaned
        self.bytesByCategory = bytesByCategory
        self.lastCleanedAt = lastCleanedAt
    }

    public mutating func record(entry: AuditLogEntry) {
        guard !entry.dryRun else { return }
        let succeededItems = entry.items.filter {
            if case .succeeded = $0.status { return true }
            return false
        }
        guard !succeededItems.isEmpty || entry.totalReclaimedBytes > 0 else { return }

        totalReclaimedBytes &+= entry.totalReclaimedBytes
        completedRunsCount += 1
        totalItemsCleaned += succeededItems.isEmpty ? entry.succeededCount : succeededItems.count

        for item in succeededItems {
            bytesByCategory[item.category, default: 0] &+= item.bytesReclaimed
        }

        if let existing = lastCleanedAt {
            if entry.timestamp > existing {
                lastCleanedAt = entry.timestamp
            }
        } else {
            lastCleanedAt = entry.timestamp
        }
    }

    public static func from(entries: [AuditLogEntry]) -> LifetimeImpactStats {
        var stats = LifetimeImpactStats()
        for entry in entries {
            stats.record(entry: entry)
        }
        return stats
    }
}

public enum ByteFormat {
    private static let style = ByteCountFormatStyle(
        style: .file,
        allowedUnits: [.bytes, .kb, .mb, .gb, .tb]
    )

    public static func string(_ bytes: UInt64) -> String {
        style.format(Int64(clamping: bytes))
    }
}
