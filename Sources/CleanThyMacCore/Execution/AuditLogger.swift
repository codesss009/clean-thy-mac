import Foundation

public actor AuditLogger {
    private let fileURL: URL
    private let statsFileURL: URL
    private let maxEntries: Int
    private var cachedEntries: [AuditLogEntry]?
    private var cachedStats: LifetimeImpactStats?

    public init(fileURL: URL? = nil, maxEntries: Int = 100) {
        if let fileURL {
            self.fileURL = fileURL
            self.statsFileURL = fileURL
                .deletingLastPathComponent()
                .appendingPathComponent("lifetime-stats.json")
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            let baseDir = appSupport.appendingPathComponent("CleanThyMac", isDirectory: true)
            self.fileURL = baseDir.appendingPathComponent("audit-log.json")
            self.statsFileURL = baseDir.appendingPathComponent("lifetime-stats.json")
        }
        self.maxEntries = maxEntries
    }

    public func loadEntries() -> [AuditLogEntry] {
        if let cachedEntries {
            return cachedEntries
        }
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            cachedEntries = []
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = (try? decoder.decode([AuditLogEntry].self, from: data)) ?? []
        cachedEntries = decoded
        return decoded
    }

    public func loadLifetimeStats() -> LifetimeImpactStats {
        if let cachedStats {
            return cachedStats
        }
        if FileManager.default.fileExists(atPath: statsFileURL.path),
           let data = try? Data(contentsOf: statsFileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let stats = try? decoder.decode(LifetimeImpactStats.self, from: data) {
                cachedStats = stats
                return stats
            }
        }
        // Backfill from existing audit-log entries if lifetime-stats.json does not exist yet
        let backfilled = LifetimeImpactStats.from(entries: loadEntries())
        if backfilled.completedRunsCount > 0 {
            try? saveLifetimeStats(backfilled)
        }
        cachedStats = backfilled
        return backfilled
    }

    public func append(_ entry: AuditLogEntry) throws {
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // Load existing stats before updating entries so backfilling sees prior history if stats file is new
        var stats = loadLifetimeStats()

        var entries = loadEntries()
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(entries)
        try data.write(to: fileURL, options: .atomic)
        cachedEntries = entries

        if !entry.dryRun {
            stats.record(entry: entry)
            try saveLifetimeStats(stats)
            cachedStats = stats
        }
    }

    public func clearAll() throws {
        // Ensure stats are backfilled before removing the log entries
        _ = loadLifetimeStats()
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
        cachedEntries = []
    }

    public func resetLifetimeStats() throws {
        if FileManager.default.fileExists(atPath: statsFileURL.path) {
            try FileManager.default.removeItem(at: statsFileURL)
        }
        cachedStats = LifetimeImpactStats()
    }

    private func saveLifetimeStats(_ stats: LifetimeImpactStats) throws {
        let dir = statsFileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(stats)
        try data.write(to: statsFileURL, options: .atomic)
    }
}
