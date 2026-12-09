import Foundation

public struct ScanContext: Sendable {
    public let homeDirectory: URL
    public let safetyPolicy: SafetyPolicy
    public let inventory: InstalledAppInventory
    public let referenceDate: Date
    public let minimumItemSizeBytes: UInt64
    public let enableSystemSnapshotTool: Bool

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        safetyPolicy: SafetyPolicy? = nil,
        inventory: InstalledAppInventory,
        referenceDate: Date = Date(),
        minimumItemSizeBytes: UInt64 = 512 * 1024,
        enableSystemSnapshotTool: Bool = true
    ) {
        self.homeDirectory = homeDirectory
        self.safetyPolicy = safetyPolicy ?? SafetyPolicy(homeDirectory: homeDirectory)
        self.inventory = inventory
        self.referenceDate = referenceDate
        self.minimumItemSizeBytes = minimumItemSizeBytes
        self.enableSystemSnapshotTool = enableSystemSnapshotTool
    }
}

public struct ScannerOutput: Sendable {
    public let items: [ScanItem]
    public let restrictedPaths: [String]

    public init(items: [ScanItem], restrictedPaths: [String] = []) {
        self.items = items
        self.restrictedPaths = restrictedPaths
    }
}

public protocol BloatScanner: Sendable {
    var category: BloatCategory { get }
    func scan(context: ScanContext, progress: @Sendable (String) -> Void) async -> ScannerOutput
}

enum ScannerHelpers {
    static func concurrentMap<T: Sendable, R: Sendable>(
        _ items: [T],
        maxConcurrency: Int = 6,
        transform: @escaping @Sendable (T) async -> R
    ) async -> [R] {
        guard !items.isEmpty else { return [] }
        let limit = max(1, min(maxConcurrency, items.count))
        var results: [R] = []
        results.reserveCapacity(items.count)

        await withTaskGroup(of: R.self) { group in
            var iterator = items.makeIterator()
            for _ in 0..<limit {
                if let next = iterator.next() {
                    group.addTask { await transform(next) }
                }
            }
            while let result = await group.next() {
                results.append(result)
                if !Task.isCancelled, let next = iterator.next() {
                    group.addTask { await transform(next) }
                }
            }
        }
        return results
    }

    static func scanChildren(
        of rootURL: URL,
        context: ScanContext,
        category: BloatCategory,
        risk: RiskLevel,
        titlePrefix: String? = nil,
        subtitle: String,
        bundleIdentifier: String? = nil,
        appName: String? = nil,
        minimumAgeDays: Int? = nil,
        rationaleBuilder: @escaping @Sendable (URL, SizedItemInfo) -> String,
        restrictedPaths: inout [String]
    ) async -> [ScanItem] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: rootURL.path) else { return [] }

        let children: [URL]
        do {
            children = try fm.contentsOfDirectory(
                at: rootURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            if isPermissionDenied(error) {
                restrictedPaths.append(rootURL.path)
            }
            return []
        }

        let runningConflict = context.inventory.isAppRunning(bundleIdentifier: bundleIdentifier, appName: appName)

        let outcomes = await concurrentMap(children) { child -> (ScanItem?, String?) in
            if Task.isCancelled { return (nil, nil) }
            guard context.safetyPolicy.validateDeletionCandidate(url: child, authorizedRoot: rootURL).isAllowed else {
                return (nil, nil)
            }

            let info = APFSSizer.measure(url: child)
            let restrictedPath = info.encounteredPermissionError ? child.path : nil
            guard info.sizeBytes >= context.minimumItemSizeBytes else {
                return (nil, restrictedPath)
            }

            if let minimumAgeDays, let modDate = info.latestModifiedDate {
                let ageDays = context.referenceDate.timeIntervalSince(modDate) / 86_400
                if ageDays < Double(minimumAgeDays) {
                    return (nil, restrictedPath)
                }
            }

            let isDirectory = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let title = titlePrefix.map { "\($0): \(child.lastPathComponent)" } ?? child.lastPathComponent

            let item = ScanItem(
                title: title,
                subtitle: subtitle,
                path: child,
                authorizedRoot: rootURL,
                kind: isDirectory ? .directory : .file,
                category: category,
                risk: risk,
                sizeBytes: info.sizeBytes,
                modifiedDate: info.latestModifiedDate,
                bundleIdentifier: bundleIdentifier,
                appName: appName,
                isRunningAppConflict: runningConflict,
                requiresAdmin: false,
                isSelected: risk == .safe && !runningConflict,
                rationale: rationaleBuilder(child, info)
            )
            return (item, restrictedPath)
        }

        var items: [ScanItem] = []
        items.reserveCapacity(outcomes.count)
        for (item, restricted) in outcomes {
            if let restricted { restrictedPaths.append(restricted) }
            if let item { items.append(item) }
        }
        return items
    }

    static func scanSingleTarget(
        at targetURL: URL,
        authorizedRoot: URL,
        title: String,
        subtitle: String,
        context: ScanContext,
        category: BloatCategory,
        risk: RiskLevel,
        bundleIdentifier: String? = nil,
        appName: String? = nil,
        rationale: String,
        restrictedPaths: inout [String]
    ) -> ScanItem? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: targetURL.path) else { return nil }
        guard context.safetyPolicy.validateDeletionCandidate(url: targetURL, authorizedRoot: authorizedRoot).isAllowed else {
            return nil
        }

        let info = APFSSizer.measure(url: targetURL)
        if info.encounteredPermissionError {
            restrictedPaths.append(targetURL.path)
        }
        guard info.sizeBytes >= context.minimumItemSizeBytes else { return nil }

        let isDirectory = (try? targetURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let runningConflict = context.inventory.isAppRunning(bundleIdentifier: bundleIdentifier, appName: appName)

        return ScanItem(
            title: title,
            subtitle: subtitle,
            path: targetURL,
            authorizedRoot: authorizedRoot,
            kind: isDirectory ? .directory : .file,
            category: category,
            risk: risk,
            sizeBytes: info.sizeBytes,
            modifiedDate: info.latestModifiedDate,
            bundleIdentifier: bundleIdentifier,
            appName: appName,
            isRunningAppConflict: runningConflict,
            requiresAdmin: false,
            isSelected: risk == .safe && !runningConflict,
            rationale: rationale
        )
    }

    static func isPermissionDenied(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && (nsError.code == NSFileReadNoPermissionError || nsError.code == NSFileReadUnknownError) {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && (nsError.code == Int(EPERM) || nsError.code == Int(EACCES)) {
            return true
        }
        return false
    }
}
