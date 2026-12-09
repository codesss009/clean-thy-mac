import Foundation

public enum PrivilegeError: LocalizedError, Sendable {
    case invalidSnapshotToken
    case userCancelledOrFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSnapshotToken:
            return "Invalid Time Machine snapshot timestamp token."
        case .userCancelledOrFailed(let detail):
            return detail.isEmpty ? "Administrator authorization was cancelled or failed." : detail
        }
    }
}

public protocol SnapshotDeleting: Sendable {
    func deleteLocalSnapshot(token: String) async throws
}

public struct AppleScriptSnapshotDeleter: SnapshotDeleting {
    public init() {}

    public func deleteLocalSnapshot(token: String) async throws {
        guard SafetyPolicy.isSnapshotTokenValid(token) else {
            throw PrivilegeError.invalidSnapshotToken
        }

        try await Task.detached(priority: .userInitiated) {
            let scriptSource = "do shell script \"/usr/bin/tmutil deletelocalsnapshots \(token)\" with administrator privileges"
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", scriptSource]

            let errPipe = Pipe()
            process.standardOutput = Pipe()
            process.standardError = errPipe

            try process.run()
            process.waitUntilExit()

            if process.terminationStatus != 0 {
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let errMsg = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                throw PrivilegeError.userCancelledOrFailed(errMsg)
            }
        }.value
    }
}
