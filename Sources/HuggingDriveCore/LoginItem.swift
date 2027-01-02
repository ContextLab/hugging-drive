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

/// A plain log of the app's pause decisions near low space and what each stop found, kept in
/// `backup-pace.log` beside the drives' logs. A pause that did not happen (2026-12-14 02:27,
/// 13.8 GB free) left nothing to trace it by.
public enum PaceLog {
    public static func decisionLine(decision: BackupPace, freeBytes: Int64, unsentBytes: Int64,
                                    limitBytes: Int64, paused: Bool) -> String {
        func gb(_ bytes: Int64, _ digits: Int) -> String { String(format: "%.\(digits)f GB", Double(bytes) / 1e9) }
        return "\(decision): free \(gb(freeBytes, 1)), unsent \(gb(unsentBytes, 2)), cache limit \(gb(limitBytes, 0)), paused before: \(paused ? "yes" : "no")"
    }

    /// Append one line, starting with the local time to the second.
    public static func write(to url: URL, _ line: String) {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let data = Data((stamp.string(from: Date()) + " " + line + "\n").utf8)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(data); try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }
}

/// The cache limit a drive runs with, fitted to the free space (`DiskGuard.fitCache`) at mount
/// and each minute after. The drive keeps the limit that was chosen.
public struct CacheFit: Equatable {
    public var chosenGB: Int
    public var limitGB: Int              // what the cache may take on disk
    public var freeBytes: Int64          // free on the Mac when fitted
    public var cachedBytes: Int64        // what the drive's cache held then, on disk
    public var countedBytes: Int64?      // the same, as rclone counts it against its limit
    public init(chosenGB: Int, limitGB: Int, freeBytes: Int64, cachedBytes: Int64, countedBytes: Int64? = nil) {
        self.chosenGB = chosenGB; self.limitGB = limitGB; self.freeBytes = freeBytes; self.cachedBytes = cachedBytes
        self.countedBytes = countedBytes
    }
    public var limited: Bool { limitGB < chosenGB }
    public var limitBytes: Int64 { Int64(limitGB) * 1_000_000_000 }
    /// The same limit in rclone's own count. rclone counts a partly read 8 MiB band as the range
    /// it read, while it takes 8 MiB on disk (68.3 GB on disk, 50.1 GB counted, 2026-12-14).
    public var rcloneLimitBytes: Int64 {
        guard let counted = countedBytes, counted > 0, cachedBytes > counted else { return limitBytes }
        return Int64(Double(limitBytes) * Double(counted) / Double(cachedBytes))
    }
}

/// Decides when a backup should pause so the drive's cache stays within its limit, and when
/// it may go on. Hugging Face took ~8-15 MB/s while Time Machine wrote 40-60 MB/s: data not
/// yet uploaded cannot leave the cache, so it grew to 397 GB against a 20 GB limit and filled
/// the disk (2026-12-09). rclone has no way to make writes wait, so the app pauses Time
/// Machine instead.
public enum DiskGuard {
    /// Pause a backup to the drive below this much free space. macOS starts purging on its own
    /// at about 15 GB free and removes a running backup's local reference snapshot, which fails
    /// the backup: 2026-12-13 21:57, "space-based purge is removing its Time Machine local
    /// reference snapshot" with ~11.8 GB free and a purge goal of 14.8 GB (RESULT 70 after
    /// 39 min). Pausing at 20 GB stops the drive's cache from taking the Mac down there.
    public static let pauseBelowFreeBytes: Int64 = 20_000_000_000
    /// A backup paused for space goes on only at this much free space, 5 GB above the pause
    /// level, so it does not stop and start again around one level.
    public static let resumeFreeBytes: Int64 = 25_000_000_000
    /// The two levels with the cache on a volume of its own. There it gives up space at once, so it
    /// cannot take the Mac down, and a pause only costs: on 2027-01-02 10:08 one at 19 GB ended 40
    /// minutes of opening and checking the disk, with 7 GB cached, and the next waited for 25 GB.
    /// Just above where macOS starts purging.
    public static func pauseBelow(ownVolume: Bool) -> Int64 { ownVolume ? 16_000_000_000 : pauseBelowFreeBytes }
    public static func resumeAt(ownVolume: Bool) -> Int64 { ownVolume ? 20_000_000_000 : resumeFreeBytes }
    /// The room the drive's cache leaves free on the Mac (`fitCache`). Well above the pause level, so
    /// uploaded files leave the cache before a backup has to pause: at 25 GB there was 5 GB between
    /// the two, and other programs took 14 GB in minutes (2026-12-30 22:08).
    public static let cacheReserveBytes: Int64 = 45_000_000_000
    /// Low space must last this long before a backup pauses for it. Another program's memory took
    /// 36 GB of swap and gave it back within half a minute (2026-12-31 04:51); a pause costs hours of
    /// checking. Meanwhile the share takes data at its slowest (`ShareServer.hold`).
    public static let dipSeconds: TimeInterval = 90
    /// Below this a backup pauses at once.
    public static let criticalFreeBytes: Int64 = 5_000_000_000
    /// A cache fitted to the disk is never made smaller than this (unless chosen smaller): less
    /// leaves too little for Time Machine's pieces and the write backlog to work.
    public static let cacheFloorGB = 10
    /// The cache is not cut below this for the sake of `cacheReserveBytes`, only when less than
    /// `resumeFreeBytes` would be left. Time Machine's local snapshot keeps the files the cache gives
    /// up, so during a backup giving them up frees nothing: free space stayed at 45 GB while the cache
    /// was cut from 40 to 11 GB, each cut leading to the next, until the backup had to fetch again
    /// what it had just read and almost stopped (2026-12-31 10:20-10:47).
    public static let cacheWorkingGB = 25
    /// Pause at 75% of the limit: the rest is room for what Time Machine writes while it stops.
    public static let pauseFraction = 0.75
    /// Go on at 50%: each restart spends minutes checking before it copies, and uploads keep
    /// going meanwhile, so the bucket never waits on the backup.
    public static let resumeFraction = 0.5

    /// `.pause` whenever the backup must not run (also when Time Machine has started again on
    /// its own); `.resume` only for a backup this guard paused. `lowFor` is how long free space has
    /// been under the pause level.
    public static func pace(unsentBytes: Int64, limitBytes: Int64, freeBytes: Int64,
                            paused: Bool, lowFor: TimeInterval = .infinity, ownVolume: Bool = false) -> BackupPace {
        let overLimit = Double(unsentBytes) >= Double(limitBytes) * pauseFraction
        // Only while something waits to upload. With nothing unsent, rclone can evict all of
        // the drive's cache down to its limit, which is fitted to leave `cacheReserveBytes` free, so
        // the space went elsewhere and stopping Time Machine gives none of it back. A backup
        // to the drive leaves bytes unsent within seconds of writing, so it is paused at the
        // next look once it adds to the cache.
        let diskLow = unsentBytes > 0 && freeBytes < pauseBelow(ownVolume: ownVolume)
            && (lowFor >= dipSeconds || freeBytes < criticalFreeBytes)
        if overLimit || diskLow { return .pause }
        if paused, Double(unsentBytes) <= Double(limitBytes) * resumeFraction,
           freeBytes >= resumeAt(ownVolume: ownVolume) { return .resume }
        return .keep
    }

    /// The cache limit a drive mounts with: the one chosen, or what leaves `cacheReserveBytes`
    /// free once the cache is full, whichever is smaller. What the drive's cache already holds
    /// counts as room, since it is within the limit. Up to `cacheWorkingGB` only `resumeFreeBytes`
    /// must stay free. Never under `cacheFloorGB` unless chosen
    /// so. In whole GB, rounded down, so the card and rclone use the same number.
    ///
    /// `inUseGB` is the limit in use while a backup runs, nil when none does. A backup's limit is not
    /// cut below `cacheWorkingGB`, or below what it is if that is less already: the cuts free nothing
    /// then, so each led to the next. At 25 GB free the limit went from 25 to 10 GB in minutes, the
    /// write limit with it to 5 GB with 6.5 GB waiting, and every write stopped (2026-12-31 15:51).
    /// When space runs out all the same the backup pauses, and the cache can shrink.
    ///
    /// `countedBytes` is what rclone counts the cache as holding, when known; see
    /// `CacheFit.rcloneLimitBytes`.
    public static func fitCache(chosenGB: Int, freeBytes: Int64, cachedBytes: Int64,
                                countedBytes: Int64? = nil, inUseGB: Int? = nil) -> CacheFit {
        func roomGB(leaving reserve: Int64) -> Int {
            Int(max(0, max(0, freeBytes) + max(0, cachedBytes) - reserve) / 1_000_000_000)
        }
        let room = max(roomGB(leaving: cacheReserveBytes),
                       min(cacheWorkingGB, roomGB(leaving: resumeFreeBytes)))
        let limit = min(chosenGB, max(room, cacheFloorGB, min(cacheWorkingGB, inUseGB ?? 0)))
        return CacheFit(chosenGB: chosenGB, limitGB: limit, freeBytes: freeBytes, cachedBytes: cachedBytes,
                        countedBytes: countedBytes)
    }

    /// The limit a running backup holds on to (`inUseGB` above). On a volume of its own the cache
    /// gives space back at once, so there it may shrink, but not under twice what waits to upload:
    /// that part cannot leave the cache, and a limit near it would stop every write.
    public static func heldGB(inUseGB: Int?, unsentBytes: Int64, ownVolume: Bool) -> Int? {
        guard let inUseGB, ownVolume else { return inUseGB }
        return min(inUseGB, Int((max(0, unsentBytes) * 2 + 999_999_999) / 1_000_000_000))
    }

    /// What the files under `folder` take on disk; 0 when it does not exist.
    public static func bytesOnDisk(in folder: URL) -> Int64 {
        var total: Int64 = 0
        FileWalk.files(in: folder) { total += Int64($1.st_blocks) * 512 }
        return total
    }

    /// Space that is free now. Finder's figure also counts what macOS could purge (local
    /// snapshots, caches): 66 GB there when only 19 GB was free.
    public static func freeBytes(at url: URL) -> Int64 {
        // A fresh URL each time: Foundation caches resource values on a URL, and the app asks
        // through the same stored URL every 3 s, so the answer stayed at its first value and the
        // low-space pause never fired (2026-12-14 04:07-04:19, 19 GB free, backup failed).
        let fresh = URL(fileURLWithPath: url.path)
        let values = try? fresh.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return values?.volumeAvailableCapacity.map(Int64.init) ?? .max
    }
}
