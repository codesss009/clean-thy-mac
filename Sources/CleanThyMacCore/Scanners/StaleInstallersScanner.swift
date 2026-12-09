import Foundation

public struct StaleInstallersScanner: BloatScanner {
    public let category: BloatCategory = .staleInstallers

    private static let installerExtensions: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]
    private static let archiveExtensions: Set<String> = ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z"]

    private let minimumInstallerAgeDays: Int
    private let minimumArchiveAgeDays: Int
    private let minimumArchiveSizeBytes: UInt64

    public init(
        minimumInstallerAgeDays: Int = 14,
        minimumArchiveAgeDays: Int = 30,
        minimumArchiveSizeBytes: UInt64 = 100 * 1024 * 1024
    ) {
        self.minimumInstallerAgeDays = minimumInstallerAgeDays
        self.minimumArchiveAgeDays = minimumArchiveAgeDays
        self.minimumArchiveSizeBytes = minimumArchiveSizeBytes
    }

    public func scan(context: ScanContext, progress: @Sendable (String) -> Void) async -> ScannerOutput {
        let downloadsRoot = context.homeDirectory.appendingPathComponent("Downloads", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: downloadsRoot.path) else {
            return ScannerOutput(items: [])
        }

        progress("Checking Downloads for forgotten installers…")
        var restricted: [String] = []
        let children: [URL]
        do {
            children = try fm.contentsOfDirectory(
                at: downloadsRoot,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            if ScannerHelpers.isPermissionDenied(error) {
                restricted.append(downloadsRoot.path)
            }
            return ScannerOutput(items: [], restrictedPaths: restricted)
        }

        var items: [ScanItem] = []
        for fileURL in children {
            if Task.isCancelled { break }
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true,
                  values.isSymbolicLink != true else {
                continue
            }

            let ext = fileURL.pathExtension.lowercased()
            let isInstaller = Self.installerExtensions.contains(ext)
            let isArchive = Self.archiveExtensions.contains(ext)
            guard isInstaller || isArchive else { continue }

            guard context.safetyPolicy.validateDeletionCandidate(url: fileURL, authorizedRoot: downloadsRoot).isAllowed else {
                continue
            }

            let info = APFSSizer.measure(url: fileURL)
            guard info.sizeBytes >= context.minimumItemSizeBytes else { continue }
            guard let modDate = info.latestModifiedDate else { continue }

            let ageDays = Int(context.referenceDate.timeIntervalSince(modDate) / 86_400)
            if isInstaller {
                guard ageDays >= minimumInstallerAgeDays else { continue }
            } else {
                guard ageDays >= minimumArchiveAgeDays, info.sizeBytes >= minimumArchiveSizeBytes else { continue }
            }

            let subtitle = isInstaller
                ? "Forgotten .\(ext) installer • \(ageDays)d old"
                : "Large stale .\(ext) archive • \(ageDays)d old"

            items.append(
                ScanItem(
                    title: fileURL.lastPathComponent,
                    subtitle: subtitle,
                    path: fileURL,
                    authorizedRoot: downloadsRoot,
                    kind: .file,
                    category: category,
                    risk: .reviewRequired,
                    sizeBytes: info.sizeBytes,
                    modifiedDate: modDate,
                    isRunningAppConflict: false,
                    requiresAdmin: false,
                    isSelected: false,
                    rationale: "Download files are never auto-selected. Review and opt in if you no longer need this installer or archive."
                )
            )
        }

        return ScannerOutput(items: items, restrictedPaths: restricted)
    }
}
