import Foundation

/// Opens the app quietly when the user logs in, so drives mount by themselves.
/// A plain launch agent: it works for any copy of the app, signed or not.
public struct LoginItem {
    public static let label = "com.contextlab.hugging-drive"
    public let plist: URL

    public init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/LaunchAgents")) {
        plist = directory.appendingPathComponent("\(Self.label).plist")
    }

    public var isEnabled: Bool { FileManager.default.fileExists(atPath: plist.path) }

    public func enable(appBundle: URL) throws {
        let contents: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": ["/usr/bin/open", "-g", "-a", appBundle.path, "--args", "--background"],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
        ]
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0)
            .write(to: plist, options: .atomic)
    }

    public func disable() { try? FileManager.default.removeItem(at: plist) }
}

public enum BackupPace: Equatable { case pause, resume, keep }

/// Decides when a backup should pause so the drive's cache stays within its limit, and when
/// it may go on. Hugging Face took ~8-15 MB/s while Time Machine wrote 40-60 MB/s: data not
/// yet uploaded cannot leave the cache, so it grew to 397 GB against a 20 GB limit and filled
/// the disk (2026-12-09). rclone has no way to make writes wait, so the app pauses Time
/// Machine instead.
public enum DiskGuard {
    public static let minimumFreeBytes: Int64 = 5_000_000_000
    /// Pause at 75% of the limit: the rest is room for what Time Machine writes while it stops.
    public static let pauseFraction = 0.75
    /// Go on at 50%: each restart spends minutes checking before it copies, and uploads keep
    /// going meanwhile, so the bucket never waits on the backup.
    public static let resumeFraction = 0.5

    /// `.pause` whenever the backup must not run (also when Time Machine has started again on
    /// its own); `.resume` only for a backup this guard paused.
    public static func pace(unsentBytes: Int64, limitBytes: Int64, freeBytes: Int64,
                            paused: Bool) -> BackupPace {
        let overLimit = Double(unsentBytes) >= Double(limitBytes) * pauseFraction
        let diskLow = unsentBytes > 0 && freeBytes < minimumFreeBytes
        if overLimit || diskLow { return .pause }
        if paused, Double(unsentBytes) <= Double(limitBytes) * resumeFraction,
           freeBytes >= minimumFreeBytes { return .resume }
        return .keep
    }

    /// Space that is free now. Finder's figure also counts what macOS could purge (local
    /// snapshots, caches): 66 GB there when only 19 GB was free.
    public static func freeBytes(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity.map(Int64.init) ?? .max
    }
}
