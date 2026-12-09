import Foundation

public struct BrowserAndAppCachesScanner: BloatScanner {
    public let category: BloatCategory = .browserAndAppCaches

    private struct CacheChildrenTarget: Sendable {
        let relativePath: String
        let titlePrefix: String
        let subtitle: String
        let bundleID: String
        let appName: String
        let rationale: String
    }

    private struct AppNamedCacheSubdirsTarget: Sendable {
        let appSupportRelativePath: String
        let subdirs: [String]
        let title: String
        let bundleID: String
        let appName: String
    }

    public init() {}

    public func scan(context: ScanContext, progress: @Sendable (String) -> Void) async -> ScannerOutput {
        let home = context.homeDirectory
        var items: [ScanItem] = []
        var restricted: [String] = []
        var coveredGenericCacheFolderNames: Set<String> = [
            "homebrew", "pnpm", "yarn", "pip", "cocoapods", "org.swift.swiftpm", "cleanthymac"
        ]

        let browserCacheRoots: [CacheChildrenTarget] = [
            CacheChildrenTarget(
                relativePath: "Library/Containers/com.apple.Safari/Data/Library/Caches",
                titlePrefix: "Safari",
                subtitle: "Safari web cache (excludes history & cookies)",
                bundleID: "com.apple.Safari",
                appName: "Safari",
                rationale: "Regenerable Safari web/image cache; bookmarks, history, and logins are untouched."
            ),
            CacheChildrenTarget(
                relativePath: "Library/Caches/Google/Chrome",
                titlePrefix: "Chrome",
                subtitle: "Chrome shader & network cache",
                bundleID: "com.google.Chrome",
                appName: "Google Chrome",
                rationale: "Regenerable Chrome cache; cookies, passwords, extensions, and bookmarks are never touched."
            ),
            CacheChildrenTarget(
                relativePath: "Library/Caches/company.thebrowser.Browser",
                titlePrefix: "Arc",
                subtitle: "Arc browser cache",
                bundleID: "company.thebrowser.Browser",
                appName: "Arc",
                rationale: "Regenerable Arc cache; Spaces, tabs, and logins remain intact."
            ),
            CacheChildrenTarget(
                relativePath: "Library/Caches/BraveSoftware/Brave-Browser",
                titlePrefix: "Brave",
                subtitle: "Brave browser cache",
                bundleID: "com.brave.Browser",
                appName: "Brave Browser",
                rationale: "Regenerable Brave cache; wallet, bookmarks, and cookies remain untouched."
            ),
            CacheChildrenTarget(
                relativePath: "Library/Caches/Firefox/Profiles",
                titlePrefix: "Firefox",
                subtitle: "Firefox profile cache",
                bundleID: "org.mozilla.firefox",
                appName: "Firefox",
                rationale: "Regenerable Firefox HTTP/media cache; logins and bookmarks remain intact."
            ),
            CacheChildrenTarget(
                relativePath: "Library/Caches/com.spotify.client",
                titlePrefix: "Spotify",
                subtitle: "Spotify audio & artwork cache",
                bundleID: "com.spotify.client",
                appName: "Spotify",
                rationale: "Regenerable Spotify streaming cache; playlists and account stay untouched."
            ),
            CacheChildrenTarget(
                relativePath: "Library/Caches/com.microsoft.teams2",
                titlePrefix: "Teams",
                subtitle: "Microsoft Teams cache",
                bundleID: "com.microsoft.teams2",
                appName: "Microsoft Teams",
                rationale: "Regenerable Teams cache; account credentials remain intact."
            )
        ]

        for target in browserCacheRoots {
            if Task.isCancelled { break }
            progress("Scanning \(target.appName) caches…")
            coveredGenericCacheFolderNames.insert(target.relativePath.components(separatedBy: "/").dropFirst(2).first?.lowercased() ?? "")
            let rootURL = home.appendingPathComponent(target.relativePath, isDirectory: true)
            let found = await ScannerHelpers.scanChildren(
                of: rootURL,
                context: context,
                category: category,
                risk: .safe,
                titlePrefix: target.titlePrefix,
                subtitle: target.subtitle,
                bundleIdentifier: target.bundleID,
                appName: target.appName,
                rationaleBuilder: { _, _ in target.rationale },
                restrictedPaths: &restricted
            )
            items.append(contentsOf: found)
        }

        // Targeted Electron cache subdirectories inside Application Support (strictly Cache/Code Cache/GPUCache only)
        let electronTargets: [AppNamedCacheSubdirsTarget] = [
            AppNamedCacheSubdirsTarget(
                appSupportRelativePath: "Library/Application Support/Code",
                subdirs: ["Cache", "CachedData", "CachedExtensionVSIXs", "GPUCache"],
                title: "VS Code",
                bundleID: "com.microsoft.VSCode",
                appName: "Visual Studio Code"
            ),
            AppNamedCacheSubdirsTarget(
                appSupportRelativePath: "Library/Application Support/Slack",
                subdirs: ["Cache", "Code Cache", "GPUCache"],
                title: "Slack",
                bundleID: "com.tinyspeck.slackmacgap",
                appName: "Slack"
            ),
            AppNamedCacheSubdirsTarget(
                appSupportRelativePath: "Library/Application Support/discord",
                subdirs: ["Cache", "Code Cache", "GPUCache"],
                title: "Discord",
                bundleID: "com.hnc.Discord",
                appName: "Discord"
            ),
            AppNamedCacheSubdirsTarget(
                appSupportRelativePath: "Library/Application Support/Figma",
                subdirs: ["Cache", "GPUCache"],
                title: "Figma",
                bundleID: "com.figma.Desktop",
                appName: "Figma"
            )
        ]

        for target in electronTargets {
            if Task.isCancelled { break }
            progress("Scanning \(target.title) cache directories…")
            let parent = home.appendingPathComponent(target.appSupportRelativePath, isDirectory: true)
            for subdir in target.subdirs {
                let cacheDir = parent.appendingPathComponent(subdir, isDirectory: true)
                if let item = ScannerHelpers.scanSingleTarget(
                    at: cacheDir,
                    authorizedRoot: parent,
                    title: "\(target.title) (\(subdir))",
                    subtitle: "Electron app regenerable cache",
                    context: context,
                    category: category,
                    risk: .safe,
                    bundleIdentifier: target.bundleID,
                    appName: target.appName,
                    rationale: "Regenerable Electron \(subdir) folder; workspaces, tokens, and settings remain intact.",
                    restrictedPaths: &restricted
                ) {
                    items.append(item)
                }
            }
        }

        // Other third-party folders inside ~/Library/Caches
        let genericCachesRoot = home.appendingPathComponent("Library/Caches", isDirectory: true)
        if FileManager.default.fileExists(atPath: genericCachesRoot.path),
           let cacheEntries = try? FileManager.default.contentsOfDirectory(
            at: genericCachesRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
           ) {
            progress("Scanning third-party app caches…")
            let covered = coveredGenericCacheFolderNames
            let catCopy = category
            let thirdPartyEntries = cacheEntries.filter { entry in
                let lowered = entry.lastPathComponent.lowercased()
                return !lowered.hasPrefix("com.apple.") &&
                    lowered != "google" &&
                    lowered != "bravesoftware" &&
                    lowered != "firefox" &&
                    !covered.contains(lowered)
            }
            let outcomes = await ScannerHelpers.concurrentMap(thirdPartyEntries) { entry -> (ScanItem?, [String]) in
                if Task.isCancelled { return (nil, []) }
                let folderName = entry.lastPathComponent
                var localRestricted: [String] = []
                let item = ScannerHelpers.scanSingleTarget(
                    at: entry,
                    authorizedRoot: genericCachesRoot,
                    title: folderName,
                    subtitle: "Application cache in ~/Library/Caches",
                    context: context,
                    category: catCopy,
                    risk: .safe,
                    bundleIdentifier: folderName.contains(".") ? folderName : nil,
                    appName: folderName,
                    rationale: "Standard macOS app cache directory; the app regenerates it automatically if needed.",
                    restrictedPaths: &localRestricted
                )
                return (item, localRestricted)
            }
            for (item, localRestricted) in outcomes {
                restricted.append(contentsOf: localRestricted)
                if let item { items.append(item) }
            }
        }

        return ScannerOutput(items: items, restrictedPaths: restricted)
    }
}
