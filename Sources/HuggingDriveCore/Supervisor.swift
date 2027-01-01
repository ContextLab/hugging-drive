import Foundation

/// What Time Machine remembers about one destination: its last result, when it tried, and
/// which backups finished. Read from /Library/Preferences/com.apple.TimeMachine.plist, which
/// any user may read; `tmutil` has no command that gives the result of the last attempt.
public struct DestinationRecord: Equatable {
    public static let preferences = URL(fileURLWithPath: "/Library/Preferences/com.apple.TimeMachine.plist")

    /// 0 when the last attempt finished; otherwise Time Machine's failure code (19: the share
    /// could not be reached, 26: the backup disk went away or the backup was stopped).
    public var lastResult: Int?
    public var attempts: [Date] = []
    public var completed: [Date] = []
    /// Whether Time Machine starts backups by itself (`tmutil enable` / `disable`).
    public var automatic = false

    public init(lastResult: Int? = nil, attempts: [Date] = [], completed: [Date] = [], automatic: Bool = false) {
        self.lastResult = lastResult; self.attempts = attempts; self.completed = completed; self.automatic = automatic
    }

    public init?(preferences data: Data, destinationID: String) {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let all = root["Destinations"] as? [[String: Any]],
              let mine = all.first(where: { $0["DestinationID"] as? String == destinationID }) else { return nil }
        lastResult = (mine["RESULT"] as? NSNumber)?.intValue
        attempts = (mine["AttemptDates"] as? [Date] ?? []).sorted()
        completed = (mine["SnapshotDates"] as? [Date] ?? []).sorted()
        automatic = (root["AutoBackup"] as? NSNumber)?.boolValue ?? false
    }

    public static func current(destinationID: String) -> DestinationRecord? {
        guard let data = try? Data(contentsOf: preferences) else { return nil }
        return DestinationRecord(preferences: data, destinationID: destinationID)
    }

    /// Time Machine checked the backup and found it damaged (501: failed earlier, 503: failed
    /// now). It will not add to it again, so trying again changes nothing: someone must decide.
    public static let damaged: Set<Int> = [501, 503]

    public var backupDamaged: Bool { lastResult.map(Self.damaged.contains) ?? false }

    /// The last attempt ended without a finished backup.
    public var lastAttemptFailed: Bool {
        guard let last = attempts.last, let result = lastResult, result != 0 else { return false }
        return completed.last.map { $0 < last } ?? true
    }

    /// The record with an attempt the app itself watched running. Time Machine's own list can
    /// lack the last attempt: on 2026-12-16 one ended with 26 while its share was gone, and the
    /// list held a single date older than the last finished backup, so nothing was tried again.
    public func including(attemptSeenRunning seen: Date?) -> DestinationRecord {
        guard let seen, (attempts.last ?? .distantPast) < seen else { return self }
        var record = self
        record.attempts.append(seen)
        return record
    }
}

/// When to try a backup again that ended without finishing, so nobody has to press a button:
/// a share that was not up yet, a backup disk that took too long to open, a dropped network.
public enum BackupRetry {
    /// Waits after the 1st, 2nd, ... retry; the last one repeats.
    public static let delays: [TimeInterval] = [60, 120, 300, 900, 1800, 3600]

    public static func delay(afterRetries retries: Int) -> TimeInterval {
        delays[min(max(retries, 0), delays.count - 1)]
    }

    /// The time to start the backup again, or nil when it should be left alone: it runs, the
    /// app paused it on purpose, it finished, or nobody wants backups (Time Machine's automatic
    /// backups are off and nobody asked for this one).
    public static func next(record: DestinationRecord, running: Bool, pausedByApp: Bool,
                            asked: Bool, retries: Int, thinning: Bool = false) -> Date? {
        // Not while the app is thinning local snapshots: the purge would remove the snapshot the
        // new backup works from, and macOS then fails that backup (code 50, 2026-12-15 19:05).
        guard !thinning, !running, !pausedByApp, !record.backupDamaged, record.automatic || asked,
              record.lastAttemptFailed, let last = record.attempts.last else { return nil }
        return last.addingTimeInterval(delay(afterRetries: retries))
    }

    /// Whether a backup that failed should wait before it is started again because what is left
    /// to send hardly leaves the Mac. Time Machine reads its disk from the bucket too, and gives
    /// up when a read takes minutes; each new start then costs a disk check and loses the work in
    /// progress (seven failures on 2026-12-24, with the Mac busy and a VPN on). While it waits,
    /// uploads have the connection to themselves. After an hour it is tried all the same.
    /// `bytesPerSecond` is nil while nothing leaves, or too little time has passed to tell.
    public static func waitsForConnection(unsentBytes: Int64, bytesPerSecond: Double?, failedAt: Date,
                                          now: Date = Date()) -> Bool {
        unsentBytes >= 1_000_000_000 && (bytesPerSecond ?? 0) < 2_000_000
            && now.timeIntervalSince(failedAt) < 3600
    }

    /// Whether a backup the app stopped itself, to restart into an update, may be started again
    /// now. Time Machine's record is not asked whether that attempt failed: backupd can give a
    /// slow cancel up and exit without writing anything (2026-12-16 23:51), and the record then
    /// still shows the backup before it as the last word.
    public static func resumesAfterRestart(record: DestinationRecord?, running: Bool, pausedByApp: Bool,
                                           thinning: Bool) -> Bool {
        !thinning && !running && !pausedByApp && !(record?.backupDamaged ?? false)
    }
}

/// One line for backup-pace.log each time the app itself asks Time Machine for a backup.
public enum BackupStartLog {
    public static func line(reason: String, record: DestinationRecord?, now: Date) -> String {
        func ago(_ date: Date?) -> String { date.map { "\(Int(now.timeIntervalSince($0))) s ago" } ?? "never" }
        let result = record?.lastResult.map(String.init) ?? "none"
        return "start backup (\(reason)): Time Machine's record RESULT \(result), "
            + "last attempt \(ago(record?.attempts.last)), last completed \(ago(record?.completed.last))"
    }
}

/// Time Machine's local snapshots of this Mac. Each keeps every block that existed when it
/// was taken, so files deleted after it, such as uploaded pieces leaving the drive's cache,
/// free no space until it goes (2026-12-09: 13 GB free, 253 GB once two were thinned).
public enum LocalSnapshots {
    public static func names(in listing: String) -> [String] {
        listing.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("com.apple.TimeMachine.") }
    }

    public static func current() -> [String] {
        names(in: Shell.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"], timeout: 30).output)
    }

    /// Below this much free space, the app asks macOS to thin local snapshots, between backups
    /// only. A snapshot goes on holding every cache file replaced after it was taken, tens of GB
    /// in one backup, and giving up cache during a backup frees none of it: on 2026-12-15 a
    /// backup that began with 52 GB free was at 25 GB in 50 min and the cache limit went from
    /// 50 to 25 GB to hold it there. So each backup should begin with the room back. The level
    /// (100 GB) is the owner's choice: a Mac with more free than that keeps its snapshots.
    public static let thinBelowBytes: Int64 = 100_000_000_000
    /// How much space to ask macOS to free by thinning: room for the cache and the reserve a
    /// paused backup waits for (`DiskGuard.resumeFreeBytes`), and at least up to the level.
    public static func thinAmount(freeBytes: Int64, cacheLimitBytes: Int64) -> Int64 {
        max(cacheLimitBytes + DiskGuard.resumeFreeBytes, thinBelowBytes - freeBytes)
    }
    /// At most one request in this time: thinning takes a while to show in the free space.
    public static let thinInterval: TimeInterval = 600

    /// Never while any Time Machine backup runs: thinning removes the oldest snapshots first,
    /// and the oldest can be the running backup's reference snapshot. macOS's own purge removed
    /// one on 2026-12-13 21:57 and the backup failed after 39 min.
    public static func shouldThin(freeBytes: Int64, snapshots: Int, lastThinned: Date?, now: Date,
                                  backupRunning: Bool = false, backupStarting: Bool = false) -> Bool {
        guard !backupRunning, !backupStarting, freeBytes < thinBelowBytes, snapshots > 0 else { return false }
        return lastThinned.map { now.timeIntervalSince($0) >= thinInterval } ?? true
    }

    /// Whether the app must look at the snapshots before it asks for a backup. On 2026-12-31 21:01
    /// a pause for low space ended as soon as 25 GB were free, before the look that comes once a
    /// minute: the old snapshot stayed, and the next backup began with 25 GB instead of 60.
    public static func looksBeforeStart(freeBytes: Int64, looked: Bool) -> Bool {
        !looked && freeBytes < thinBelowBytes
    }

    /// Look once, and thin if that is right (`shouldThin`). True when it thinned. A backup that is
    /// stopping still counts as running for some seconds: `waitForIdle` is how long to wait for its end.
    public static func clear(freeBytes: Int64, cacheLimitBytes: Int64, lastThinned: Date?, now: Date = Date(),
                             waitForIdle: TimeInterval = 0, running: () -> Bool, count: () -> Int,
                             thin: (_ snapshots: Int, _ bytes: Int64) -> Void) -> Bool {
        let deadline = Date().addingTimeInterval(waitForIdle)
        var busy = running()
        while busy && Date() < deadline { usleep(500_000); busy = running() }
        let snapshots = busy ? 0 : count()
        guard shouldThin(freeBytes: freeBytes, snapshots: snapshots, lastThinned: lastThinned, now: now,
                         backupRunning: busy) else { return false }
        thin(snapshots, thinAmount(freeBytes: freeBytes, cacheLimitBytes: cacheLimitBytes))
        return true
    }

    /// Ask macOS to free `bytes` by removing local snapshots, oldest first; no password needed.
    @discardableResult
    public static func thin(bytes: Int64) -> Bool {
        Shell.run("/usr/bin/tmutil", ["thinlocalsnapshots", "/", "\(bytes)", "4"], timeout: 300).succeeded
    }
}

extension TimeMachine {
    /// Read through Time Machine's own disk image on the backup disk (the names and sizes of its
    /// pieces) before a backup starts. On a cold cache every lookup waits for the bucket, and
    /// Time Machine gave up opening the image after 47 s, calling it "damaged and missing band 0"
    /// (2026-12-10). Returns how many pieces were read.
    @discardableResult
    public static func warm(backupFolder: URL) -> Int {
        let manager = FileManager.default
        var count = 0
        let bundles = (try? DiskImage.backupBundles(in: backupFolder)) ?? []
        for bundle in bundles {
            for part in ["bands", "mapped"] {
                let folder = bundle.appendingPathComponent(part)
                for name in (try? manager.contentsOfDirectory(atPath: folder.path)) ?? [] {
                    if (try? manager.attributesOfItem(atPath: folder.appendingPathComponent(name).path)) != nil { count += 1 }
                }
            }
            for name in ["Info.plist", "Info.bckup"] {
                _ = try? Data(contentsOf: bundle.appendingPathComponent(name))
            }
        }
        return count
    }
}
