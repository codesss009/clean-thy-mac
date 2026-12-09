import Foundation

public enum TimeMachineSnapshotParser {
    /// Parses lines like: `com.apple.TimeMachine.2026-12-09-101530.local`
    public static func parseSnapshotTokens(from output: String) -> [String] {
        var tokens: [String] = []
        let lines = output.components(separatedBy: .newlines)
        let regex = try? NSRegularExpression(pattern: #"com\.apple\.TimeMachine\.(\d{4}-\d{2}-\d{2}-\d{6})"#)

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let regex else { continue }
            let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            if let match = regex.firstMatch(in: trimmed, range: range),
               match.numberOfRanges >= 2,
               let tokenRange = Range(match.range(at: 1), in: trimmed) {
                let token = String(trimmed[tokenRange])
                if SafetyPolicy.isSnapshotTokenValid(token) {
                    tokens.append(token)
                }
            }
        }
        return Array(Set(tokens)).sorted(by: >)
    }
}

public struct HiddenSystemHogsScanner: BloatScanner {
    public let category: BloatCategory = .hiddenSystemHogs

    private static let protectedOrphanVendorPrefixes: Set<String> = [
        "apple", "icloud", "cloudkit", "syncservices", "crashreporter",
        "cleanthymac", "addressbook", "callhistorydb", "knowledge",
        "dock", "finder", "spotlight", "systempreferences", "group containers"
    ]

    public init() {}

    public func scan(context: ScanContext, progress: @Sendable (String) -> Void) async -> ScannerOutput {
        let home = context.homeDirectory
        var items: [ScanItem] = []
        var restricted: [String] = []

        // 1. Time Machine APFS Local Snapshots
        if context.enableSystemSnapshotTool {
            progress("Checking Time Machine local APFS snapshots…")
            let snapshotItems = scanLocalSnapshots(context: context)
            items.append(contentsOf: snapshotItems)
        }

        // 2. Diagnostic & Crash Reports + User Logs (> 7 days old)
        let logRoots: [(String, String, Int)] = [
            ("Library/Logs/DiagnosticReports", "Crash & diagnostic reports", 7),
            ("Library/Logs", "Application log folders", 7)
        ]
        for (relPath, subtitle, ageDays) in logRoots {
            if Task.isCancelled { break }
            progress("Scanning \(subtitle)…")
            let root = home.appendingPathComponent(relPath, isDirectory: true)
            let found = await ScannerHelpers.scanChildren(
                of: root,
                context: context,
                category: category,
                risk: .safe,
                subtitle: subtitle,
                minimumAgeDays: ageDays,
                rationaleBuilder: { _, _ in
                    "Historical diagnostic/application log older than \(ageDays) days; safe to remove."
                },
                restrictedPaths: &restricted
            )
            // Avoid duplicating DiagnosticReports if it also appeared under Library/Logs
            let filtered = found.filter { $0.path?.lastPathComponent != "DiagnosticReports" }
            items.append(contentsOf: filtered)
        }

        // 3. Mail Downloads attachment cache (never touches V* mailbox stores)
        let mailDownloadRoots = [
            "Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
            "Library/Mail Downloads"
        ]
        for relPath in mailDownloadRoots {
            if Task.isCancelled { break }
            progress("Scanning Mail attachment caches…")
            let root = home.appendingPathComponent(relPath, isDirectory: true)
            let found = await ScannerHelpers.scanChildren(
                of: root,
                context: context,
                category: category,
                risk: .caution,
                titlePrefix: "Mail Download",
                subtitle: "Cached email attachment copy",
                bundleIdentifier: "com.apple.mail",
                appName: "Mail",
                rationaleBuilder: { _, _ in
                    "Temporary copy created when previewing Mail attachments; original emails stay intact on your mail server/mailbox."
                },
                restrictedPaths: &restricted
            )
            items.append(contentsOf: found)
        }

        // 4. Orphaned App Leftovers in Application Support & Containers (>30 days untouched & app not installed)
        let orphanRoots: [(String, String)] = [
            ("Library/Application Support", "Orphaned Application Support"),
            ("Library/Containers", "Orphaned App Sandbox Container")
        ]
        for (relPath, subtitle) in orphanRoots {
            if Task.isCancelled { break }
            progress("Checking \(subtitle)…")
            let root = home.appendingPathComponent(relPath, isDirectory: true)
            let found = await scanOrphanedFolders(
                at: root,
                subtitle: subtitle,
                context: context,
                restrictedPaths: &restricted
            )
            items.append(contentsOf: found)
        }

        return ScannerOutput(items: items, restrictedPaths: restricted)
    }

    private func scanOrphanedFolders(
        at rootURL: URL,
        subtitle: String,
        context: ScanContext,
        restrictedPaths: inout [String]
    ) async -> [ScanItem] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: rootURL.path) else { return [] }

        let children: [URL]
        do {
            children = try fm.contentsOfDirectory(
                at: rootURL,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            if ScannerHelpers.isPermissionDenied(error) {
                restrictedPaths.append(rootURL.path)
            }
            return []
        }

        let candidateDirs = children.filter { child in
            let name = child.lastPathComponent
            let lowered = name.lowercased()
            if lowered.hasPrefix("com.apple.") ||
               lowered.hasPrefix("group.com.apple.") ||
               Self.protectedOrphanVendorPrefixes.contains(lowered) {
                return false
            }
            if context.inventory.isAppInstalled(folderName: name) {
                return false
            }
            return context.safetyPolicy.validateDeletionCandidate(url: child, authorizedRoot: rootURL).isAllowed
        }

        let categoryCopy = category
        let outcomes = await ScannerHelpers.concurrentMap(candidateDirs) { child -> (ScanItem?, String?) in
            if Task.isCancelled { return (nil, nil) }
            let info = APFSSizer.measure(url: child)
            let restricted = info.encounteredPermissionError ? child.path : nil
            guard info.sizeBytes >= context.minimumItemSizeBytes else { return (nil, restricted) }
            guard let modDate = info.latestModifiedDate else { return (nil, restricted) }
            let ageDays = Int(context.referenceDate.timeIntervalSince(modDate) / 86_400)
            guard ageDays >= 30 else { return (nil, restricted) }

            let name = child.lastPathComponent
            let item = ScanItem(
                title: name,
                subtitle: "\(subtitle) • \(ageDays)d untouched",
                path: child,
                authorizedRoot: rootURL,
                kind: .directory,
                category: categoryCopy,
                risk: .caution,
                sizeBytes: info.sizeBytes,
                modifiedDate: modDate,
                isRunningAppConflict: false,
                requiresAdmin: false,
                isSelected: false,
                rationale: "No matching installed app found in /Applications or ~/Applications, and untouched for \(ageDays) days."
            )
            return (item, restricted)
        }

        var items: [ScanItem] = []
        items.reserveCapacity(outcomes.count)
        for (item, restricted) in outcomes {
            if let restricted { restrictedPaths.append(restricted) }
            if let item { items.append(item) }
        }
        return items
    }

    private func scanLocalSnapshots(context: ScanContext) -> [ScanItem] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
        process.arguments = ["listlocalsnapshots", "/"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return []
        }

        guard process.terminationStatus == 0 else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return [] }

        let tokens = TimeMachineSnapshotParser.parseSnapshotTokens(from: output)
        guard !tokens.isEmpty else { return [] }

        let overview = DiskVolumeInspector.currentOverview()
        let estimatedPerSnapshot = overview.purgeableEstimatedBytes / UInt64(max(1, tokens.count))

        return tokens.map { token in
            ScanItem(
                title: "Time Machine Snapshot (\(token))",
                subtitle: "Hidden APFS local snapshot • Admin required",
                path: nil,
                authorizedRoot: nil,
                snapshotDateToken: token,
                kind: .timeMachineSnapshot,
                category: category,
                risk: .caution,
                sizeBytes: estimatedPerSnapshot,
                modifiedDate: nil,
                isRunningAppConflict: false,
                requiresAdmin: true,
                isSelected: false,
                rationale: "APFS local snapshots don't appear in Finder and count toward macOS 'System Data'. Deleting frees shared purgeable blocks."
            )
        }
    }
}
