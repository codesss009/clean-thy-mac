import AppKit
import CleanThyMacCore
import Foundation
import SwiftUI

/// Renders deterministic, sample-data screenshots of the real SwiftUI interface for the README.
///
/// Usage (from a built app binary):
/// `CleanThyMac --render-screenshots <output-directory>`
///
/// This never scans or modifies the user's disk: it builds an in-memory `ScanReport` with
/// fictional paths under `/Users/demo` and writes PNGs using `NSView.cacheDisplay`.
@MainActor
enum ScreenshotRenderer {
    static let flag = "--render-screenshots"

    static func runIfRequested() -> Bool {
        guard let flagIndex = CommandLine.arguments.firstIndex(of: flag),
              CommandLine.arguments.indices.contains(flagIndex + 1)
        else { return false }

        let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[flagIndex + 1], isDirectory: true)
        Task { @MainActor in
            await render(to: outputDirectory)
            NSApp.terminate(nil)
        }
        return true
    }

    private static func render(to outputDirectory: URL) async {
        try? FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let fixtureDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CleanThyMacScreenshot-\(UUID().uuidString)", isDirectory: true)
        SampleData.writeFixtures(to: fixtureDirectory)

        let viewModel = CleanerViewModel(
            auditLogger: AuditLogger(fileURL: fixtureDirectory.appendingPathComponent("audit-log.json"))
        )
        viewModel.diskOverview = SampleData.diskOverview
        viewModel.scanReport = SampleData.report
        viewModel.phase = .presenting
        try? await Task.sleep(for: .milliseconds(500))
        viewModel.auditHistory = SampleData.auditHistory
        viewModel.lifetimeStats = SampleData.lifetimeStats

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "CleanThyMac"
        window.contentView = NSHostingView(rootView: ContentView(viewModel: viewModel))
        window.setContentSize(NSSize(width: 1240, height: 800))
        window.center()
        window.makeKeyAndOrderFront(nil)

        let shots: [(String, SidebarDestination, Double)] = [
            ("overview", .overview, 1.2),
            ("developer-detail", .category(.developerToolchain), 1.0),
            ("audit-history", .history, 1.0)
        ]

        for (name, destination, delay) in shots {
            viewModel.selectedDestination = destination
            try? await Task.sleep(for: .seconds(delay))
            writePNG(of: window, to: outputDirectory.appendingPathComponent("\(name).png"))
        }

        window.orderOut(nil)
    }

    private static func writePNG(of window: NSWindow, to url: URL) {
        guard let frameView = window.contentView?.superview ?? window.contentView else { return }
        let bounds = frameView.bounds
        guard let representation = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        frameView.cacheDisplay(in: bounds, to: representation)
        guard let data = representation.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
    }
}

private enum SampleData {
    static let diskOverview = DiskVolumeOverview(
        volumeName: "Macintosh HD",
        totalBytes: 1_000_000_000_000,
        availableImportantBytes: 452_000_000_000,
        availableBasicBytes: 512_000_000_000
    )

    private static func item(
        _ title: String,
        _ subtitle: String,
        path: String,
        category: BloatCategory,
        risk: RiskLevel,
        bytes: UInt64,
        selected: Bool,
        running: Bool = false,
        admin: Bool = false,
        rationale: String
    ) -> ScanItem {
        let url = URL(fileURLWithPath: path)
        return ScanItem(
            title: title,
            subtitle: subtitle,
            path: url,
            authorizedRoot: url.deletingLastPathComponent(),
            kind: .directory,
            category: category,
            risk: risk,
            sizeBytes: bytes,
            modifiedDate: Date().addingTimeInterval(-86_400 * 24),
            isRunningAppConflict: running,
            requiresAdmin: admin,
            isSelected: selected,
            rationale: rationale
        )
    }

    static let report = ScanReport(
        scannedAt: Date().addingTimeInterval(-120),
        durationSeconds: 4.8,
        diskOverview: diskOverview,
        permissionStatus: PermissionStatus(hasFullDiskAccess: true, restrictedPathsEncountered: []),
        items: [
            item("DerivedData", "Xcode build intermediates", path: "/Users/demo/Library/Developer/Xcode/DerivedData", category: .developerToolchain, risk: .safe, bytes: 6_400_000_000, selected: true, rationale: "Regenerated automatically by Xcode on the next build."),
            item("CoreSimulator Caches", "iOS simulator runtimes", path: "/Users/demo/Library/Developer/CoreSimulator/Caches", category: .developerToolchain, risk: .safe, bytes: 2_800_000_000, selected: true, rationale: "Simulator caches are rebuilt on demand."),
            item("Homebrew Downloads", "Bottle & source tarballs", path: "/Users/demo/Library/Caches/Homebrew/downloads", category: .developerToolchain, risk: .safe, bytes: 1_200_000_000, selected: true, rationale: "Installed formulas keep working; only cached downloads are removed."),
            item("npm Cache", "Node package tarballs", path: "/Users/demo/.npm/_cacache", category: .developerToolchain, risk: .safe, bytes: 890_000_000, selected: true, rationale: "npm repopulates this cache from the registry."),
            item("Xcode Archives", "Signed app archives", path: "/Users/demo/Library/Developer/Xcode/Archives", category: .developerToolchain, risk: .caution, bytes: 3_100_000_000, selected: false, rationale: "Archives may be needed for App Store resubmission or symbolication."),
            item("iOS DeviceSupport", "Debug symbols for old iOS versions", path: "/Users/demo/Library/Developer/Xcode/iOS DeviceSupport", category: .developerToolchain, risk: .caution, bytes: 1_900_000_000, selected: false, rationale: "Only needed when debugging on an older device with that iOS version."),
            item("Docker VM Disk", "Container & image storage", path: "/Users/demo/Library/Containers/com.docker.docker/Data/vms", category: .developerToolchain, risk: .reviewRequired, bytes: 12_400_000_000, selected: false, rationale: "Deleting the VM disk removes all local images, containers, and volumes."),

            item("Time Machine Snapshot", "Local APFS snapshot", path: "/Volumes/com.apple.TimeMachine.localsnapshots", category: .hiddenSystemHogs, risk: .caution, bytes: 8_200_000_000, selected: false, admin: true, rationale: "Thinning snapshots requires administrator authentication and removes local restore points."),
            item("Diagnostic Reports", "Crash & spin logs older than 7 days", path: "/Users/demo/Library/Logs/DiagnosticReports", category: .hiddenSystemHogs, risk: .safe, bytes: 240_000_000, selected: true, rationale: "Historical diagnostics only; new reports continue to be written."),
            item("Mail Downloads", "Attachment copies already saved", path: "/Users/demo/Library/Containers/com.apple.mail/Data/Library/Mail Downloads", category: .hiddenSystemHogs, risk: .caution, bytes: 1_400_000_000, selected: false, rationale: "Attachments remain in Mail; this folder only holds downloaded copies."),
            item("OldAppLeftovers", "Orphaned Application Support folder", path: "/Users/demo/Library/Application Support/OldAppLeftovers", category: .hiddenSystemHogs, risk: .caution, bytes: 620_000_000, selected: false, rationale: "No matching app is installed and the folder has not been touched in 30+ days."),

            item("Google Chrome", "HTTP & GPU cache", path: "/Users/demo/Library/Caches/Google/Chrome", category: .browserAndAppCaches, risk: .safe, bytes: 1_800_000_000, selected: true, rationale: "Regenerable web cache. Cookies, history, bookmarks, and logins are excluded."),
            item("Safari", "Website & image cache", path: "/Users/demo/Library/Caches/com.apple.Safari", category: .browserAndAppCaches, risk: .safe, bytes: 640_000_000, selected: true, rationale: "Safari rebuilds its cache as you browse."),
            item("Visual Studio Code", "GPU & code cache", path: "/Users/demo/Library/Application Support/Code/GPUCache", category: .browserAndAppCaches, risk: .safe, bytes: 420_000_000, selected: true, running: true, rationale: "Regenerated by VS Code. Quit the app to clean it without a warning."),
            item("Slack", "Service worker & media cache", path: "/Users/demo/Library/Caches/com.tinyspeck.slackmacgap", category: .browserAndAppCaches, risk: .safe, bytes: 1_100_000_000, selected: true, rationale: "Cached channel media and renderer data."),
            item("Discord", "Cache & code cache", path: "/Users/demo/Library/Caches/com.hnc.Discord", category: .browserAndAppCaches, risk: .safe, bytes: 760_000_000, selected: true, rationale: "Discord downloads media again on demand."),

            item("Xcode_16.2.xip", "Installer download", path: "/Users/demo/Downloads/Xcode_16.2.xip", category: .staleInstallers, risk: .reviewRequired, bytes: 3_400_000_000, selected: false, rationale: "You have already installed Xcode; keep this only if you need to reinstall offline."),
            item("Figma.dmg", "Installer download", path: "/Users/demo/Downloads/Figma.dmg", category: .staleInstallers, risk: .reviewRequired, bytes: 180_000_000, selected: false, rationale: "Figma updates itself; the original disk image is normally safe to remove.")
        ]
    )

    private static func result(_ title: String, _ category: BloatCategory, _ bytes: UInt64) -> CleanupItemResult {
        CleanupItemResult(
            id: UUID(),
            title: title,
            targetDescription: "/Users/demo/Library/\(title)",
            category: category,
            bytesReclaimed: bytes,
            methodDescription: "Moved to Trash",
            status: .succeeded
        )
    }

    static let auditHistory: [AuditLogEntry] = [
        AuditLogEntry(
            timestamp: Date().addingTimeInterval(-86_400),
            dryRun: false,
            deletionMode: .moveToTrash,
            totalReclaimedBytes: 14_900_000_000,
            succeededCount: 8,
            skippedCount: 1,
            failedCount: 0,
            items: [
                result("DerivedData", .developerToolchain, 6_400_000_000),
                result("Chrome Cache", .browserAndAppCaches, 1_800_000_000),
                result("Diagnostic Reports", .hiddenSystemHogs, 240_000_000)
            ]
        ),
        AuditLogEntry(
            timestamp: Date().addingTimeInterval(-86_400 * 9),
            dryRun: false,
            deletionMode: .moveToTrash,
            totalReclaimedBytes: 3_800_000_000,
            succeededCount: 4,
            skippedCount: 0,
            failedCount: 0,
            items: [result("npm Cache", .developerToolchain, 890_000_000)]
        )
    ]

    static let lifetimeStats = LifetimeImpactStats(
        totalReclaimedBytes: 128_400_000_000,
        completedRunsCount: 23,
        totalItemsCleaned: 312,
        bytesByCategory: [
            .developerToolchain: 62_400_000_000,
            .hiddenSystemHogs: 28_700_000_000,
            .browserAndAppCaches: 33_100_000_000,
            .staleInstallers: 4_200_000_000
        ],
        lastCleanedAt: Date().addingTimeInterval(-86_400)
    )

    static func writeFixtures(to directory: URL) {
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        if let entries = try? encoder.encode(auditHistory) {
            try? entries.write(to: directory.appendingPathComponent("audit-log.json"), options: .atomic)
        }
        if let stats = try? encoder.encode(lifetimeStats) {
            try? stats.write(to: directory.appendingPathComponent("lifetime-stats.json"), options: .atomic)
        }
    }
}
