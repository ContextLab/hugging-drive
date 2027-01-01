import XCTest
@testable import HuggingDriveCore

/// The parts that keep a backup going without anyone pressing a button: reading Time
/// Machine's own record of how the last attempt ended, deciding when to try again, freeing
/// space held by local snapshots, and reading the backup image before a start.
final class SupervisorTests: XCTestCase {
    /// This Mac's entry for the bucket's backup share in /Library/Preferences/
    /// com.apple.TimeMachine.plist on 2026-12-10, after the app paused a backup (RESULT 26).
    static let preferences = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        	<key>AutoBackup</key>
        	<false/>
        	<key>Destinations</key>
        	<array>
        		<dict>
        			<key>AttemptDates</key>
        			<array>
        				<date>2026-12-08T14:20:55Z</date>
        				<date>2026-12-09T21:36:38Z</date>
        				<date>2026-12-10T09:42:55Z</date>
        				<date>2026-12-10T09:43:58Z</date>
        				<date>2026-12-10T09:47:46Z</date>
        				<date>2026-12-10T12:40:20Z</date>
        			</array>
        			<key>DestinationID</key>
        			<string>5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70</string>
        			<key>FilesystemTypeName</key>
        			<string>apfs</string>
        			<key>LastKnownVolumeName</key>
        			<string>hd4455</string>
        			<key>NetworkURL</key>
        			<string>smb://hd4455@127.0.0.1:4455/hd4455</string>
        			<key>RESULT</key>
        			<integer>26</integer>
        		</dict>
        	</array>
        </dict>
        </plist>
        """
    static let id = "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70"
    static let lastAttempt = ISO8601DateFormatter().date(from: "2026-12-10T12:40:20Z")!

    func testTimeMachineRecordIsReadFromItsPreferences() throws {
        let record = try XCTUnwrap(DestinationRecord(preferences: Data(Self.preferences.utf8), destinationID: Self.id))
        XCTAssertEqual(record.lastResult, 26)
        XCTAssertEqual(record.attempts.count, 6)
        XCTAssertEqual(record.attempts.last, Self.lastAttempt)
        XCTAssertEqual(record.completed, [])
        XCTAssertFalse(record.automatic)
        XCTAssertTrue(record.lastAttemptFailed)
        XCTAssertNil(DestinationRecord(preferences: Data(Self.preferences.utf8), destinationID: "NOT-THERE"))

        // A backup that finished after its last attempt, as Time Machine writes it.
        var root = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(Self.preferences.utf8), format: nil) as? [String: Any])
        var mine = (root["Destinations"] as! [[String: Any]])[0]
        mine["RESULT"] = 0
        mine["SnapshotDates"] = [Self.lastAttempt.addingTimeInterval(3 * 3600)]
        root["Destinations"] = [mine]
        root["AutoBackup"] = true
        let done = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        let finished = try XCTUnwrap(DestinationRecord(preferences: done, destinationID: Self.id))
        XCTAssertFalse(finished.lastAttemptFailed)
        XCTAssertTrue(finished.automatic)

        // Seen 2026-12-16 16:31: an attempt ended with 26 while the share was gone, and Time
        // Machine's list of attempts held one date older than the last finished backup. The app
        // had watched that attempt run, and what it saw counts as an attempt.
        mine["RESULT"] = 26
        mine["AttemptDates"] = [ISO8601DateFormatter().date(from: "2026-12-08T14:20:55Z")!]
        mine["SnapshotDates"] = [ISO8601DateFormatter().date(from: "2026-12-16T07:04:48Z")!]
        root["Destinations"] = [mine]
        let stale = try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        let unlisted = try XCTUnwrap(DestinationRecord(preferences: stale, destinationID: Self.id))
        XCTAssertFalse(unlisted.lastAttemptFailed)
        let seenRunning = ISO8601DateFormatter().date(from: "2026-12-16T21:31:20Z")!
        let seen = unlisted.including(attemptSeenRunning: seenRunning)
        XCTAssertTrue(seen.lastAttemptFailed)
        XCTAssertEqual(seen.attempts.last, seenRunning)
        XCTAssertEqual(BackupRetry.next(record: seen, running: false, pausedByApp: false, asked: false, retries: 0),
                       seenRunning.addingTimeInterval(BackupRetry.delays[0]))
        XCTAssertNil(BackupRetry.next(record: unlisted, running: false, pausedByApp: false, asked: false, retries: 0))
        // Nothing seen, or seen before the listed attempt: the record stays as Time Machine wrote it.
        XCTAssertEqual(unlisted.including(attemptSeenRunning: nil).attempts, unlisted.attempts)
        XCTAssertEqual(seen.including(attemptSeenRunning: seenRunning.addingTimeInterval(-60)).attempts, seen.attempts)
        // A backup that finished after the app last saw it run did not fail.
        XCTAssertFalse(finished.including(attemptSeenRunning: Self.lastAttempt.addingTimeInterval(3600)).lastAttemptFailed)

        // This Mac's own file: every destination tmutil lists has a record the app can read.
        let info = Shell.run("/usr/bin/tmutil", ["destinationinfo"]).output
        let ids = info.split(separator: "\n").filter { $0.hasPrefix("ID") }
            .compactMap { $0.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) }
        for destination in ids {
            XCTAssertNotNil(DestinationRecord.current(destinationID: destination), destination)
        }
    }

    /// Seen 2026-12-16 23:50: the app stopped a backup to restart into an update; backupd gave up
    /// ("Backupd exiting because cancellation took too long") and recorded nothing, so the record
    /// still said RESULT 0 with no failed attempt, and the backup was never started again.
    func testABackupStoppedForAnUpdateGoesOnWhateverTheRecordSays() {
        let completed = ISO8601DateFormatter().date(from: "2026-12-17T04:19:07Z")!
        let unrecorded = DestinationRecord(lastResult: 0, attempts: [completed.addingTimeInterval(-9000)],
                                           completed: [completed], automatic: true)
        XCTAssertFalse(unrecorded.lastAttemptFailed)
        // The retry rule has nothing to go by, asked or not.
        XCTAssertNil(BackupRetry.next(record: unrecorded, running: false, pausedByApp: false, asked: true, retries: 0))
        // The app's own marker does not depend on the record.
        XCTAssertTrue(BackupRetry.resumesAfterRestart(record: unrecorded, running: false, pausedByApp: false, thinning: false))
        XCTAssertTrue(BackupRetry.resumesAfterRestart(record: nil, running: false, pausedByApp: false, thinning: false))
        // Not on top of a running backup, a pause for uploads, a thinning, or a damaged set.
        XCTAssertFalse(BackupRetry.resumesAfterRestart(record: unrecorded, running: true, pausedByApp: false, thinning: false))
        XCTAssertFalse(BackupRetry.resumesAfterRestart(record: unrecorded, running: false, pausedByApp: true, thinning: false))
        XCTAssertFalse(BackupRetry.resumesAfterRestart(record: unrecorded, running: false, pausedByApp: false, thinning: true))
        let damaged = DestinationRecord(lastResult: 503, attempts: [completed], completed: [], automatic: true)
        XCTAssertFalse(BackupRetry.resumesAfterRestart(record: damaged, running: false, pausedByApp: false, thinning: false))
    }

    /// Seven backups failed in one evening (2026-12-24) because each was started into a connection
    /// that gave 0-3 uploads a minute. The next one waits for the connection, but not for ever.
    func testAFailedBackupWaitsForTheConnection() {
        let failed = Self.lastAttempt, soon = failed.addingTimeInterval(120)
        let gb: Int64 = 1_000_000_000
        // 19 GB waiting: at 30 KB/s, or with nothing leaving at all, wait; at 10 MB/s go on.
        XCTAssertTrue(BackupRetry.waitsForConnection(unsentBytes: 19 * gb, bytesPerSecond: 30_000, failedAt: failed, now: soon))
        XCTAssertTrue(BackupRetry.waitsForConnection(unsentBytes: 19 * gb, bytesPerSecond: nil, failedAt: failed, now: soon))
        XCTAssertFalse(BackupRetry.waitsForConnection(unsentBytes: 19 * gb, bytesPerSecond: 10_000_000, failedAt: failed, now: soon))
        // Little is waiting: the connection keeps up, whatever its speed.
        XCTAssertFalse(BackupRetry.waitsForConnection(unsentBytes: gb / 2, bytesPerSecond: nil, failedAt: failed, now: soon))
        // After an hour the backup is tried all the same.
        XCTAssertFalse(BackupRetry.waitsForConnection(unsentBytes: 19 * gb, bytesPerSecond: nil, failedAt: failed,
                                                      now: failed.addingTimeInterval(3600)))
    }

    func testAFailedBackupIsTriedAgainLaterEachTime() {
        let failed = DestinationRecord(lastResult: 26, attempts: [Self.lastAttempt.addingTimeInterval(-60), Self.lastAttempt],
                                       completed: [], automatic: true)
        XCTAssertEqual(BackupRetry.next(record: failed, running: false, pausedByApp: false, asked: false, retries: 0),
                       Self.lastAttempt.addingTimeInterval(60))
        XCTAssertEqual(BackupRetry.next(record: failed, running: false, pausedByApp: false, asked: false, retries: 1),
                       Self.lastAttempt.addingTimeInterval(120))
        XCTAssertEqual(BackupRetry.next(record: failed, running: false, pausedByApp: false, asked: false, retries: 40),
                       Self.lastAttempt.addingTimeInterval(3600))
        // Running, or paused on purpose until uploads catch up: nothing to retry.
        XCTAssertNil(BackupRetry.next(record: failed, running: true, pausedByApp: false, asked: false, retries: 0))
        XCTAssertNil(BackupRetry.next(record: failed, running: false, pausedByApp: true, asked: false, retries: 0))

        // Automatic backups off: only a backup someone asked for is tried again.
        var manual = failed
        manual.automatic = false
        XCTAssertNil(BackupRetry.next(record: manual, running: false, pausedByApp: false, asked: false, retries: 0))
        XCTAssertEqual(BackupRetry.next(record: manual, running: false, pausedByApp: false, asked: true, retries: 0),
                       Self.lastAttempt.addingTimeInterval(60))

        // Time Machine found the backup damaged (2026-12-10 08:08): it refuses every start.
        for code in [501, 503] {
            var damaged = failed
            damaged.lastResult = code
            XCTAssertTrue(damaged.backupDamaged)
            XCTAssertNil(BackupRetry.next(record: damaged, running: false, pausedByApp: false, asked: true, retries: 0))
        }
        XCTAssertFalse(failed.backupDamaged)

        // Finished after the last attempt, or never tried: nothing to retry.
        var finished = failed
        finished.lastResult = 0
        finished.completed = [Self.lastAttempt.addingTimeInterval(600)]
        XCTAssertNil(BackupRetry.next(record: finished, running: false, pausedByApp: false, asked: true, retries: 0))
        XCTAssertNil(BackupRetry.next(record: DestinationRecord(automatic: true), running: false, pausedByApp: false,
                                      asked: true, retries: 0))
    }

    /// The cache limit goes to rclone in bytes, so "20 GB" means the same to rclone as on the card.
    func testCacheLimitIsGivenInDecimalBytes() {
        XCTAssertEqual(DriveEngine.cacheLimitArgument(gigabytes: 20), "20000000000B")
        // New drives get 50 GB: at 20 GB a backup paused every 15-20 min of copying (2026-12-11).
        XCTAssertEqual(Drive(name: "N", namespace: "someone", bucket: "n").cacheLimitGB, 50)
        // rclone takes it: a bad size stops it before it does anything else.
        let rclone = Shell.rclone!
        let bad = Shell.run(rclone, ["nfsmount", ":memory:", "/nonexistent-hd-test", "--vfs-cache-max-size", "20000000000X"], timeout: 10)
        XCTAssertTrue(bad.error.contains("bad suffix"), bad.error)
        let good = Shell.run(rclone, ["nfsmount", ":memory:", "/nonexistent-hd-test", "--vfs-cache-max-size",
                                      DriveEngine.cacheLimitArgument(gigabytes: 20)], timeout: 10)
        XCTAssertFalse(good.error.contains("vfs-cache-max-size"), good.error)
    }

    /// A drive that holds a backup keeps its own list of the bucket's files instead of listing
    /// ~100,000 pieces again every 5 minutes; other drives keep rclone's default.
    func testBackupDrivesNeverReListTheirFiles() {
        var drive = Drive(id: "listing", name: "Listing", namespace: "someone", bucket: "listing")
        XCTAssertEqual(DriveEngine.listingArguments(for: drive), [])
        drive.backup = BackupImage(volumeName: "Listing Backup", sizeGB: 100)
        XCTAssertEqual(DriveEngine.listingArguments(for: drive), ["--dir-cache-time", "87600h"])
        // rclone itself takes the value (a bad duration would stop the mount).
        let help = Shell.run(Shell.rclone!, ["nfsmount", "--help"]).output
        XCTAssertTrue(help.contains("--dir-cache-time Duration"), "rclone has no --dir-cache-time")
    }

    /// The upload rate shown while paused comes from how fast what is left to send falls
    /// (2026-12-11 08:16:27-08:17:28: 10.49 GB -> 9.88 GB in 61 s, about 10 MB/s).
    func testDrainRateFollowsWhatIsLeftToSend() {
        var rate = DrainRate()
        let start = Date()
        XCTAssertNil(rate.sample(unsentBytes: 10_490_000_000, at: start))
        XCTAssertNil(rate.sample(unsentBytes: 10_480_000_000, at: start.addingTimeInterval(5)))   // too soon
        let speed = rate.sample(unsentBytes: 9_880_000_000, at: start.addingTimeInterval(61))
        XCTAssertEqual(speed ?? 0, 10_000_000, accuracy: 10_000)
        // New writes: measured again from here.
        XCTAssertNil(rate.sample(unsentBytes: 12_000_000_000, at: start.addingTimeInterval(70)))
        XCTAssertNil(rate.sample(unsentBytes: 11_990_000_000, at: start.addingTimeInterval(75)))
        XCTAssertEqual(rate.sample(unsentBytes: 11_800_000_000, at: start.addingTimeInterval(90)) ?? 0,
                       10_000_000, accuracy: 10_000)
    }

    func testLocalSnapshotsAreThinnedOnlyWhenSpaceRunsLow() {
        let listing = """
            Snapshots for disk /:
            com.apple.TimeMachine.2026-12-10-050444.local
            com.apple.TimeMachine.2026-12-10-074108.local
            """
        XCTAssertEqual(LocalSnapshots.names(in: listing), ["com.apple.TimeMachine.2026-12-10-050444.local",
                                                          "com.apple.TimeMachine.2026-12-10-074108.local"])
        XCTAssertEqual(LocalSnapshots.names(in: "Snapshots for disk /:\n"), [])
        // This Mac's own list reads the same way tmutil prints it.
        XCTAssertEqual(LocalSnapshots.current(),
                       LocalSnapshots.names(in: Shell.run("/usr/bin/tmutil", ["listlocalsnapshots", "/"]).output))

        let now = Date()
        XCTAssertTrue(LocalSnapshots.shouldThin(freeBytes: 13_000_000_000, snapshots: 2, lastThinned: nil, now: now))
        XCTAssertFalse(LocalSnapshots.shouldThin(freeBytes: 253_000_000_000, snapshots: 2, lastThinned: nil, now: now))
        XCTAssertFalse(LocalSnapshots.shouldThin(freeBytes: 13_000_000_000, snapshots: 0, lastThinned: nil, now: now))
        XCTAssertFalse(LocalSnapshots.shouldThin(freeBytes: 13_000_000_000, snapshots: 2,
                                                 lastThinned: now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(LocalSnapshots.shouldThin(freeBytes: 13_000_000_000, snapshots: 2,
                                                lastThinned: now.addingTimeInterval(-601), now: now))
    }

    /// Thinning removes the oldest local snapshots, which can be a running backup's reference
    /// snapshot: macOS's own purge did exactly that on 2026-12-13 21:57 and the backup failed.
    /// So never while any backup runs. Between backups they are thinned below 100 GB free.
    func testLocalSnapshotsAreNeverThinnedWhileABackupRuns() {
        let now = Date()
        XCTAssertEqual(LocalSnapshots.thinBelowBytes, 100_000_000_000)
        XCTAssertFalse(LocalSnapshots.shouldThin(freeBytes: 11_800_000_000, snapshots: 2, lastThinned: nil, now: now,
                                                 backupRunning: true))
        XCTAssertTrue(LocalSnapshots.shouldThin(freeBytes: 11_800_000_000, snapshots: 2, lastThinned: nil, now: now,
                                                backupRunning: false))
        // A backup paused for space (under 20 GB) waits for 25 GB: thinning gets it there.
        XCTAssertTrue(LocalSnapshots.shouldThin(freeBytes: 22_000_000_000, snapshots: 2, lastThinned: nil, now: now,
                                                backupRunning: false))
        // Each backup's snapshot goes on to hold tens of GB of cache files replaced after it
        // was taken: on 2026-12-15 a backup that started with 52 GB free was down to 25 GB in
        // 50 min and the cache limit was cut from 50 to 25 GB to hold it there, while giving up
        // cache freed nothing. So between backups the snapshots go while under 100 GB is free
        // (the owner's choice of level), and stay on a Mac with more room than that.
        XCTAssertTrue(LocalSnapshots.shouldThin(freeBytes: 25_000_000_000, snapshots: 2, lastThinned: nil, now: now,
                                                backupRunning: false))
        XCTAssertTrue(LocalSnapshots.shouldThin(freeBytes: 99_000_000_000, snapshots: 1, lastThinned: nil, now: now,
                                                backupRunning: false))
        XCTAssertFalse(LocalSnapshots.shouldThin(freeBytes: 100_000_000_000, snapshots: 2, lastThinned: nil, now: now,
                                                 backupRunning: false))
        XCTAssertFalse(LocalSnapshots.shouldThin(freeBytes: 99_000_000_000, snapshots: 2, lastThinned: nil, now: now,
                                                 backupRunning: true))
        // 2026-12-15 19:04: a backup completed, the app asked for thinning at 19:04:31 (a purge
        // that took 91.8 s) and for a backup at 19:04:37. The purge removed that backup's
        // reference snapshot: "Failing in-progress backup: space-based purge is removing its
        // Time Machine local reference snapshot", BACKUP_FAILED_NO_SPACE_FOR_LOCAL_SNAPSHOT (50).
        // So no thinning while the app is starting a backup, and no start while it thins.
        XCTAssertFalse(LocalSnapshots.shouldThin(freeBytes: 65_000_000_000, snapshots: 3, lastThinned: nil, now: now,
                                                 backupRunning: false, backupStarting: true))
        XCTAssertTrue(LocalSnapshots.shouldThin(freeBytes: 65_000_000_000, snapshots: 3, lastThinned: nil, now: now,
                                                backupRunning: false, backupStarting: false))
        let failed = DestinationRecord(lastResult: 19, attempts: [now.addingTimeInterval(-600)], completed: [], automatic: true)
        XCTAssertNotNil(BackupRetry.next(record: failed, running: false, pausedByApp: false, asked: false, retries: 0))
        XCTAssertNil(BackupRetry.next(record: failed, running: false, pausedByApp: false, asked: false, retries: 0,
                                      thinning: true))
        XCTAssertEqual(BackupStartLog.line(reason: "retry 2", record: failed, now: now),
                       "start backup (retry 2): Time Machine's record RESULT 19, last attempt 600 s ago, last completed never")
        // How much to ask for: room for the cache and the reserve, and at least up to the level.
        XCTAssertEqual(LocalSnapshots.thinAmount(freeBytes: 25_000_000_000, cacheLimitBytes: 50_000_000_000), 75_000_000_000)
        XCTAssertEqual(LocalSnapshots.thinAmount(freeBytes: 10_000_000_000, cacheLimitBytes: 50_000_000_000), 90_000_000_000)
        XCTAssertEqual(LocalSnapshots.thinAmount(freeBytes: 99_000_000_000, cacheLimitBytes: 10_000_000_000), 35_000_000_000)
        XCTAssertFalse(LocalSnapshots.shouldThin(freeBytes: 22_000_000_000, snapshots: 2,
                                                 lastThinned: now.addingTimeInterval(-60), now: now, backupRunning: false))
    }

    /// 2026-12-31 21:00: a pause for low space, Time Machine still stopping, 25 GB free 40 s later.
    /// The app asked for the next backup at once and the old snapshot went on holding its space.
    func testSnapshotsAreClearedBeforeABackupIsAskedForAgain() {
        XCTAssertTrue(LocalSnapshots.looksBeforeStart(freeBytes: 25_600_000_000, looked: false))
        XCTAssertFalse(LocalSnapshots.looksBeforeStart(freeBytes: 25_600_000_000, looked: true), "one look, then it starts")
        XCTAssertFalse(LocalSnapshots.looksBeforeStart(freeBytes: 100_000_000_000, looked: false))

        func clear(stoppingFor: TimeInterval, wait: TimeInterval, snapshots: Int = 1) -> [Int64] {
            let end = Date().addingTimeInterval(stoppingFor)
            var asked: [Int64] = []
            let thinned = LocalSnapshots.clear(
                freeBytes: 25_000_000_000, cacheLimitBytes: 50_000_000_000, lastThinned: nil, waitForIdle: wait,
                running: { Date() < end }, count: { snapshots }, thin: { _, bytes in asked.append(bytes) })
            XCTAssertEqual(thinned, !asked.isEmpty)
            return asked
        }
        XCTAssertEqual(clear(stoppingFor: 1.5, wait: 10), [75_000_000_000], "waits for the backup to end, then thins once")
        XCTAssertEqual(clear(stoppingFor: 30, wait: 1), [], "never while a backup runs")
        XCTAssertEqual(clear(stoppingFor: 1.5, wait: 0), [], "the look once a minute does not wait")
        XCTAssertEqual(clear(stoppingFor: 0, wait: 10, snapshots: 0), [])
    }

    /// A real Time Machine-style image on a backup-disk folder: every piece is looked at.
    func testBackupImageIsReadThroughBeforeABackupStarts() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("hd-warm-\(UUID().uuidString.prefix(8))/TimeMachine")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        XCTAssertEqual(TimeMachine.warm(backupFolder: folder), 0)

        let image = folder.appendingPathComponent("somemac.sparsebundle")
        let made = Shell.run("/usr/bin/hdiutil", ["create", "-size", "200m", "-type", "SPARSEBUNDLE", "-fs", "APFS",
                                                    "-volname", "HDWarm-\(UUID().uuidString.prefix(6))", image.path])
        XCTAssertTrue(made.succeeded, made.error)
        let pieces = ["bands", "mapped"].reduce(0) { total, part in
            total + ((try? FileManager.default.contentsOfDirectory(atPath: image.appendingPathComponent(part).path))?.count ?? 0)
        }
        XCTAssertGreaterThan(pieces, 0)
        XCTAssertEqual(TimeMachine.warm(backupFolder: folder), pieces)
    }
}
