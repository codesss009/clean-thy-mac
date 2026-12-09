import Foundation

public struct DeveloperToolchainScanner: BloatScanner {
    public let category: BloatCategory = .developerToolchain

    private struct SingleCacheSpec: Sendable {
        let relativePath: String
        let parentRelativePath: String
        let title: String
        let subtitle: String
        let risk: RiskLevel
        let bundleID: String?
        let appName: String?
        let rationale: String
    }

    private struct ChildrenRootSpec: Sendable {
        let relativePath: String
        let titlePrefix: String?
        let subtitle: String
        let risk: RiskLevel
        let bundleID: String?
        let appName: String?
        let rationale: String
    }

    public init() {}

    public func scan(context: ScanContext, progress: @Sendable (String) -> Void) async -> ScannerOutput {
        let home = context.homeDirectory
        var items: [ScanItem] = []
        var restricted: [String] = []

        let childrenRoots: [ChildrenRootSpec] = [
            ChildrenRootSpec(
                relativePath: "Library/Developer/Xcode/DerivedData",
                titlePrefix: "DerivedData",
                subtitle: "Xcode build intermediates & index",
                risk: .safe,
                bundleID: "com.apple.dt.Xcode",
                appName: "Xcode",
                rationale: "Xcode regenerates DerivedData automatically on your next build."
            ),
            ChildrenRootSpec(
                relativePath: "Library/Developer/Xcode/iOS DeviceSupport",
                titlePrefix: "iOS DeviceSupport",
                subtitle: "Debug symbols for older iOS versions",
                risk: .caution,
                bundleID: "com.apple.dt.Xcode",
                appName: "Xcode",
                rationale: "Debug symbols for connected iOS builds; safe to remove for iOS versions you no longer debug."
            ),
            ChildrenRootSpec(
                relativePath: "Library/Developer/Xcode/watchOS DeviceSupport",
                titlePrefix: "watchOS DeviceSupport",
                subtitle: "Debug symbols for watchOS devices",
                risk: .caution,
                bundleID: "com.apple.dt.Xcode",
                appName: "Xcode",
                rationale: "Debug symbols for watchOS; re-downloaded automatically if needed."
            ),
            ChildrenRootSpec(
                relativePath: "Library/Developer/Xcode/Archives",
                titlePrefix: "Xcode Archive",
                subtitle: "Archived release builds (.xcarchive)",
                risk: .caution,
                bundleID: "com.apple.dt.Xcode",
                appName: "Xcode",
                rationale: "Old build archives; keep archives needed for App Store symbolication."
            ),
            ChildrenRootSpec(
                relativePath: "Library/Developer/CoreSimulator/Caches",
                titlePrefix: "Simulator Cache",
                subtitle: "iOS/macOS CoreSimulator dyld caches",
                risk: .safe,
                bundleID: "com.apple.iphonesimulator",
                appName: "Simulator",
                rationale: "Regenerable dyld shared caches used by Xcode Simulators."
            ),
            ChildrenRootSpec(
                relativePath: "Library/Caches/Homebrew",
                titlePrefix: "Homebrew",
                subtitle: "Downloaded Homebrew bottles & casks",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Already-installed Homebrew bottle archives; safe to clear without affecting installed formulas."
            )
        ]

        for spec in childrenRoots {
            if Task.isCancelled { break }
            progress("Scanning \(spec.subtitle)…")
            let rootURL = home.appendingPathComponent(spec.relativePath, isDirectory: true)
            let found = await ScannerHelpers.scanChildren(
                of: rootURL,
                context: context,
                category: category,
                risk: spec.risk,
                titlePrefix: spec.titlePrefix,
                subtitle: spec.subtitle,
                bundleIdentifier: spec.bundleID,
                appName: spec.appName,
                rationaleBuilder: { _, _ in spec.rationale },
                restrictedPaths: &restricted
            )
            items.append(contentsOf: found)
        }

        let singleTargets: [SingleCacheSpec] = [
            SingleCacheSpec(
                relativePath: ".npm/_cacache",
                parentRelativePath: ".npm",
                title: "npm Package Cache",
                subtitle: "Cached npm tarballs & metadata",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Regenerable npm download cache; does not touch project node_modules."
            ),
            SingleCacheSpec(
                relativePath: "Library/Caches/pnpm",
                parentRelativePath: "Library/Caches",
                title: "pnpm Store Cache",
                subtitle: "Cached pnpm package metadata",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Regenerable pnpm cache directory."
            ),
            SingleCacheSpec(
                relativePath: "Library/Caches/Yarn",
                parentRelativePath: "Library/Caches",
                title: "Yarn Package Cache",
                subtitle: "Cached Yarn archives",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Regenerable Yarn download cache."
            ),
            SingleCacheSpec(
                relativePath: "Library/Caches/pip",
                parentRelativePath: "Library/Caches",
                title: "pip Wheel Cache",
                subtitle: "Cached Python wheels & HTTP responses",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Regenerable Python pip cache; installed virtualenvs are unaffected."
            ),
            SingleCacheSpec(
                relativePath: ".cache/uv",
                parentRelativePath: ".cache",
                title: "uv Python Cache",
                subtitle: "Cached uv wheels & builds",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Regenerable uv package cache; safe to clear."
            ),
            SingleCacheSpec(
                relativePath: ".cargo/registry/cache",
                parentRelativePath: ".cargo/registry",
                title: "Cargo Crate Cache",
                subtitle: "Downloaded Rust .crate archives",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Downloaded crate tarballs; Cargo re-downloads as needed without breaking source checkouts."
            ),
            SingleCacheSpec(
                relativePath: ".gradle/caches",
                parentRelativePath: ".gradle",
                title: "Gradle Dependency Cache",
                subtitle: "Cached JVM/Android build artifacts",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Regenerable Gradle dependency cache; next build re-fetches required artifacts."
            ),
            SingleCacheSpec(
                relativePath: "Library/Caches/CocoaPods",
                parentRelativePath: "Library/Caches",
                title: "CocoaPods Spec & Pod Cache",
                subtitle: "Cached iOS/macOS CocoaPods archives",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Regenerable CocoaPods download cache."
            ),
            SingleCacheSpec(
                relativePath: "Library/Caches/org.swift.swiftpm",
                parentRelativePath: "Library/Caches",
                title: "SwiftPM Package Cache",
                subtitle: "Cached Swift Package Manager repositories",
                risk: .safe,
                bundleID: nil,
                appName: nil,
                rationale: "Global SwiftPM download cache; projects re-resolve cleanly."
            ),
            SingleCacheSpec(
                relativePath: "Library/Containers/com.docker.docker/Data/vms",
                parentRelativePath: "Library/Containers/com.docker.docker/Data",
                title: "Docker Desktop VM Disk",
                subtitle: "Docker virtual machine disk image",
                risk: .reviewRequired,
                bundleID: "com.docker.docker",
                appName: "Docker",
                rationale: "High impact: deleting this removes all local Docker containers, images, and volumes. Prefer `docker system prune` first."
            ),
            SingleCacheSpec(
                relativePath: "Library/Group Containers/H7V7GJ9664.com.orbstack/data",
                parentRelativePath: "Library/Group Containers/H7V7GJ9664.com.orbstack",
                title: "OrbStack VM & Container Data",
                subtitle: "OrbStack Linux VMs and container images",
                risk: .reviewRequired,
                bundleID: "dev.kdrag0n.MacVirt",
                appName: "OrbStack",
                rationale: "High impact: contains OrbStack VMs and Docker images. Review carefully before removing."
            )
        ]

        for spec in singleTargets {
            if Task.isCancelled { break }
            progress("Scanning \(spec.title)…")
            let target = home.appendingPathComponent(spec.relativePath)
            let parent = home.appendingPathComponent(spec.parentRelativePath, isDirectory: true)
            if let item = ScannerHelpers.scanSingleTarget(
                at: target,
                authorizedRoot: parent,
                title: spec.title,
                subtitle: spec.subtitle,
                context: context,
                category: category,
                risk: spec.risk,
                bundleIdentifier: spec.bundleID,
                appName: spec.appName,
                rationale: spec.rationale,
                restrictedPaths: &restricted
            ) {
                items.append(item)
            }
        }

        return ScannerOutput(items: items, restrictedPaths: restricted)
    }
}
