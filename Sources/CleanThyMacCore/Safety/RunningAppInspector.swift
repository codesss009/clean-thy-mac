import AppKit
import Foundation

public struct InstalledAppInventory: Sendable {
    public let bundleIdentifiers: Set<String>
    public let normalizedAppNames: Set<String>
    public let runningBundleIdentifiers: Set<String>
    public let runningAppNames: Set<String>

    public init(
        bundleIdentifiers: Set<String>,
        normalizedAppNames: Set<String>,
        runningBundleIdentifiers: Set<String>,
        runningAppNames: Set<String>
    ) {
        self.bundleIdentifiers = bundleIdentifiers
        self.normalizedAppNames = normalizedAppNames
        self.runningBundleIdentifiers = runningBundleIdentifiers
        self.runningAppNames = runningAppNames
    }

    public func isAppRunning(bundleIdentifier: String?, appName: String?) -> Bool {
        if let bundleID = bundleIdentifier?.lowercased(), runningBundleIdentifiers.contains(bundleID) {
            return true
        }
        if let name = appName.map(Self.normalizeName), runningAppNames.contains(name) {
            return true
        }
        return false
    }

    public func isAppInstalled(folderName: String) -> Bool {
        let lowered = folderName.lowercased()
        if bundleIdentifiers.contains(lowered) {
            return true
        }
        let normalized = Self.normalizeName(folderName)
        if normalizedAppNames.contains(normalized) {
            return true
        }
        // Match prefix/token patterns like "com.vendor.AppName" against installed app names
        let components = lowered.split(separator: ".").map(String.init)
        if let last = components.last, normalizedAppNames.contains(Self.normalizeName(last)) {
            return true
        }
        return false
    }

    public static func normalizeName(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: ".app", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }
}

public protocol AppEnvironmentInspecting: Sendable {
    func currentInventory() -> InstalledAppInventory
}

public struct SystemAppEnvironmentInspector: AppEnvironmentInspecting {
    private let applicationSearchRoots: [URL]

    public init(applicationSearchRoots: [URL]? = nil) {
        if let applicationSearchRoots {
            self.applicationSearchRoots = applicationSearchRoots
        } else {
            let home = FileManager.default.homeDirectoryForCurrentUser
            self.applicationSearchRoots = [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications", isDirectory: true),
                home.appendingPathComponent("Applications", isDirectory: true)
            ]
        }
    }

    public func currentInventory() -> InstalledAppInventory {
        var bundleIDs = Set<String>()
        var appNames = Set<String>()
        let fm = FileManager.default

        for root in applicationSearchRoots where fm.fileExists(atPath: root.path) {
            if let entries = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for entry in entries {
                    collectApp(at: entry, bundleIDs: &bundleIDs, appNames: &appNames, depth: 0, fm: fm)
                }
            }
        }

        let runningApps = NSWorkspace.shared.runningApplications
        var runningBundleIDs = Set<String>()
        var runningNames = Set<String>()

        for app in runningApps {
            if let bid = app.bundleIdentifier?.lowercased() {
                runningBundleIDs.insert(bid)
                bundleIDs.insert(bid)
            }
            if let name = app.localizedName {
                let norm = InstalledAppInventory.normalizeName(name)
                if !norm.isEmpty {
                    runningNames.insert(norm)
                    appNames.insert(norm)
                }
            }
        }

        return InstalledAppInventory(
            bundleIdentifiers: bundleIDs,
            normalizedAppNames: appNames,
            runningBundleIdentifiers: runningBundleIDs,
            runningAppNames: runningNames
        )
    }

    private func collectApp(
        at url: URL,
        bundleIDs: inout Set<String>,
        appNames: inout Set<String>,
        depth: Int,
        fm: FileManager
    ) {
        if url.pathExtension.lowercased() == "app" {
            let baseName = InstalledAppInventory.normalizeName(url.deletingPathExtension().lastPathComponent)
            if !baseName.isEmpty {
                appNames.insert(baseName)
            }
            let plistURL = url.appendingPathComponent("Contents/Info.plist")
            if let data = try? Data(contentsOf: plistURL),
               let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                if let bid = dict["CFBundleIdentifier"] as? String {
                    bundleIDs.insert(bid.lowercased())
                }
                if let name = dict["CFBundleName"] as? String {
                    let norm = InstalledAppInventory.normalizeName(name)
                    if !norm.isEmpty { appNames.insert(norm) }
                }
                if let displayName = dict["CFBundleDisplayName"] as? String {
                    let norm = InstalledAppInventory.normalizeName(displayName)
                    if !norm.isEmpty { appNames.insert(norm) }
                }
            }
            return
        }

        guard depth < 1 else { return }
        if let values = try? url.resourceValues(forKeys: [.isDirectoryKey]), values.isDirectory == true,
           let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for child in children {
                collectApp(at: child, bundleIDs: &bundleIDs, appNames: &appNames, depth: depth + 1, fm: fm)
            }
        }
    }
}
