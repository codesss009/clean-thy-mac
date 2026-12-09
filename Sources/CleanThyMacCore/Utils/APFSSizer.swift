import Darwin
import Foundation

public struct SizedItemInfo: Sendable {
    public let sizeBytes: UInt64
    public let latestModifiedDate: Date?
    public let encounteredPermissionError: Bool

    public init(sizeBytes: UInt64, latestModifiedDate: Date?, encounteredPermissionError: Bool) {
        self.sizeBytes = sizeBytes
        self.latestModifiedDate = latestModifiedDate
        self.encounteredPermissionError = encounteredPermissionError
    }
}

/// Computes APFS-accurate allocated disk usage using POSIX `fts_open` / `fts_read`
/// with zero per-file Foundation URL/Dictionary allocations and no symlink traversal.
public enum APFSSizer {
    public static func measure(url: URL) -> SizedItemInfo {
        let path = url.path
        var rootStat = stat()
        guard lstat(path, &rootStat) == 0 else {
            let err = errno
            let isPerm = (err == EACCES || err == EPERM)
            return SizedItemInfo(sizeBytes: 0, latestModifiedDate: nil, encounteredPermissionError: isPerm)
        }

        let rootModTime = dateFromTimespec(rootStat.st_mtimespec)
        let fileType = rootStat.st_mode & S_IFMT

        // Never follow symlinks
        if fileType == S_IFLNK {
            return SizedItemInfo(sizeBytes: 0, latestModifiedDate: rootModTime, encounteredPermissionError: false)
        }

        // Fast path for a single regular file (no fts tree setup needed)
        if fileType == S_IFREG {
            let allocated = allocatedBytes(from: rootStat)
            return SizedItemInfo(sizeBytes: allocated, latestModifiedDate: rootModTime, encounteredPermissionError: false)
        }

        guard fileType == S_IFDIR else {
            return SizedItemInfo(sizeBytes: 0, latestModifiedDate: rootModTime, encounteredPermissionError: false)
        }

        var totalBytes: UInt64 = 0
        var latestSec: Int = rootStat.st_mtimespec.tv_sec
        var latestNsec: Int = rootStat.st_mtimespec.tv_nsec
        var permissionError = false

        let cPath = strdup(path)
        defer { free(cPath) }
        var argv: [UnsafeMutablePointer<CChar>?] = [cPath, nil]

        // FTS_PHYSICAL: never follow symlinks
        // FTS_NOCHDIR: thread-safe (never mutates process cwd)
        // FTS_XDEV: never cross mount points / APFS firmlinks into separate volumes
        guard let ftsp = argv.withUnsafeMutableBufferPointer({ buf in
            fts_open(buf.baseAddress, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil)
        }) else {
            let err = errno
            return SizedItemInfo(
                sizeBytes: 0,
                latestModifiedDate: rootModTime,
                encounteredPermissionError: err == EACCES || err == EPERM
            )
        }
        defer { fts_close(ftsp) }

        while let ent = fts_read(ftsp) {
            let info = Int32(ent.pointee.fts_info)
            switch info {
            case FTS_F:
                let st = ent.pointee.fts_statp.pointee
                totalBytes &+= allocatedBytes(from: st)
                let mtime = st.st_mtimespec
                if mtime.tv_sec > latestSec || (mtime.tv_sec == latestSec && mtime.tv_nsec > latestNsec) {
                    latestSec = mtime.tv_sec
                    latestNsec = mtime.tv_nsec
                }
            case FTS_D:
                let mtime = ent.pointee.fts_statp.pointee.st_mtimespec
                if mtime.tv_sec > latestSec || (mtime.tv_sec == latestSec && mtime.tv_nsec > latestNsec) {
                    latestSec = mtime.tv_sec
                    latestNsec = mtime.tv_nsec
                }
            case FTS_DNR, FTS_ERR, FTS_NS:
                let err = ent.pointee.fts_errno
                if err == EACCES || err == EPERM {
                    permissionError = true
                }
            default:
                break
            }
        }

        let latestDate = Date(timeIntervalSince1970: TimeInterval(latestSec) + TimeInterval(latestNsec) / 1_000_000_000)
        return SizedItemInfo(
            sizeBytes: totalBytes,
            latestModifiedDate: latestDate,
            encounteredPermissionError: permissionError
        )
    }

    @inline(__always)
    private static func allocatedBytes(from st: stat) -> UInt64 {
        if st.st_blocks > 0 {
            return UInt64(st.st_blocks) &* 512
        }
        return st.st_size > 0 ? UInt64(st.st_size) : 0
    }

    @inline(__always)
    private static func dateFromTimespec(_ ts: timespec) -> Date {
        Date(timeIntervalSince1970: TimeInterval(ts.tv_sec) + TimeInterval(ts.tv_nsec) / 1_000_000_000)
    }
}

public enum DiskVolumeInspector {
    public static func currentOverview(at volumeURL: URL = URL(fileURLWithPath: "/")) -> DiskVolumeOverview {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]
        let values = try? volumeURL.resourceValues(forKeys: keys)
        let name = values?.volumeName ?? "Macintosh HD"
        let total = UInt64(max(0, values?.volumeTotalCapacity ?? 0))
        let important = UInt64(max(0, values?.volumeAvailableCapacityForImportantUsage ?? 0))
        let basic = UInt64(max(0, values?.volumeAvailableCapacity ?? 0))

        return DiskVolumeOverview(
            volumeName: name,
            totalBytes: total,
            availableImportantBytes: max(important, basic),
            availableBasicBytes: basic
        )
    }
}
