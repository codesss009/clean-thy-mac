import Foundation

public enum SafetyValidationResult: Equatable, Sendable {
    case allowed(canonicalURL: URL)
    case blocked(reason: String)

    public var isAllowed: Bool {
        if case .allowed = self { return true }
        return false
    }
}

/// Immutable path and symlink guardrail engine.
/// Protects system directories, critical user folders, credentials, and browser/mail databases.
public struct SafetyPolicy: Sendable {
    public let homeDirectory: URL

    private let protectedExactRoots: [String]
    private let protectedSubtreePrefixes: [String]
    private let protectedPathComponents: Set<String>

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let canonicalHome = Self.canonicalPath(homeDirectory)
        self.homeDirectory = URL(fileURLWithPath: canonicalHome, isDirectory: true)

        let systemProtected = [
            "/System",
            "/usr",
            "/bin",
            "/sbin",
            "/Library/Apple",
            "/private/var/db",
            "/private/var/vm",
            "/Applications",
            "/System/Applications",
            "/Library/Application Support/Apple"
        ]

        let userCritical = [
            "Documents",
            "Desktop",
            "Pictures",
            "Movies",
            "Music",
            ".ssh",
            ".gnupg",
            ".aws",
            ".kube",
            ".config/gh",
            "Library/Keychains",
            "Library/Messages",
            "Library/Mobile Documents",
            "Library/Application Support/MobileSync",
            "Library/Cookies",
            "Library/Accounts",
            "Library/Calendars",
            "Library/Contacts",
            "Library/Reminders",
            "Library/Notes"
        ].map { URL(fileURLWithPath: canonicalHome).appendingPathComponent($0).path }

        let parentRootsThatCannotBeDeletedDirectly = [
            "/",
            "/Library",
            "/Library/Caches",
            "/private",
            "/private/var",
            "/Users",
            canonicalHome,
            "\(canonicalHome)/Library",
            "\(canonicalHome)/Library/Caches",
            "\(canonicalHome)/Library/Logs",
            "\(canonicalHome)/Library/Application Support",
            "\(canonicalHome)/Library/Containers",
            "\(canonicalHome)/Library/Developer",
            "\(canonicalHome)/Library/Developer/Xcode",
            "\(canonicalHome)/Downloads"
        ]

        self.protectedSubtreePrefixes = (systemProtected + userCritical).map { Self.canonicalString($0) }
        self.protectedExactRoots = parentRootsThatCannotBeDeletedDirectly.map { Self.canonicalString($0) }
        self.protectedPathComponents = [
            "cookies",
            "cookies.binarycookies",
            "login data",
            "login data for account",
            "web data",
            "local storage",
            "indexeddb",
            "bookmarks",
            "bookmarks.plist",
            "history.db",
            "chat.db",
            "keychains",
            "mobilesync",
            "preferences",
            ".ssh",
            ".gnupg"
        ]
    }

    public func validateDeletionCandidate(url: URL, authorizedRoot: URL?) -> SafetyValidationResult {
        guard url.isFileURL else {
            return .blocked(reason: "Non-file URL is not permitted.")
        }

        // Reject symbolic links directly so we never traverse or delete across symlink boundaries.
        if let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
            return .blocked(reason: "Symbolic links are never deleted directly.")
        }

        let canonicalCandidate = Self.canonicalPath(url)

        // 1. Must not be a protected top-level root.
        if protectedExactRoots.contains(canonicalCandidate) {
            return .blocked(reason: "Protected top-level directory cannot be deleted.")
        }

        // 2. Must not reside inside any protected system or critical user subtree.
        for prefix in protectedSubtreePrefixes {
            if Self.isSameOrChild(path: canonicalCandidate, parent: prefix) {
                return .blocked(reason: "Path resides inside protected root: \(prefix)")
            }
        }

        // 3. Must not contain sensitive credential/database component names.
        let loweredComponents = URL(fileURLWithPath: canonicalCandidate).pathComponents.map { $0.lowercased() }
        for component in loweredComponents {
            if protectedPathComponents.contains(component) || component.hasSuffix(".keychain-db") {
                return .blocked(reason: "Contains protected user data component '\(component)'.")
            }
        }

        // 4. Must remain strictly inside an explicit authorized scan root (TOCTOU / traversal guard).
        guard let authorizedRoot else {
            return .blocked(reason: "Missing authorized scan root for path validation.")
        }

        let canonicalRoot = Self.canonicalPath(authorizedRoot)
        guard canonicalCandidate != canonicalRoot,
              Self.isStrictChild(path: canonicalCandidate, parent: canonicalRoot) else {
            return .blocked(reason: "Path escapes authorized scan root '\(canonicalRoot)'.")
        }

        return .allowed(canonicalURL: URL(fileURLWithPath: canonicalCandidate))
    }

    public static func isSnapshotTokenValid(_ token: String) -> Bool {
        let pattern = #"^\d{4}-\d{2}-\d{2}-\d{6}$"#
        return token.range(of: pattern, options: .regularExpression) != nil
    }

    private static func canonicalPath(_ url: URL) -> String {
        canonicalString(url.resolvingSymlinksInPath().standardizedFileURL.path)
    }

    private static func canonicalString(_ path: String) -> String {
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        if resolved.count > 1 && resolved.hasSuffix("/") {
            return String(resolved.dropLast())
        }
        return resolved
    }

    private static func isSameOrChild(path: String, parent: String) -> Bool {
        if path == parent { return true }
        return isStrictChild(path: path, parent: parent)
    }

    private static func isStrictChild(path: String, parent: String) -> Bool {
        let prefix = parent == "/" ? "/" : parent + "/"
        return path.hasPrefix(prefix)
    }
}
