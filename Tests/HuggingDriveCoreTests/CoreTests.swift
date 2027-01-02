import XCTest
import CommonCrypto
import CryptoKit
@testable import HuggingDriveCore

/// Everything here is real: the login keychain, a real S3 server (rclone's own, on
/// localhost), a real rclone mount, and real encrypted disk images made by macOS.
final class CoreTests: XCTestCase {
    static var work: URL!
    static var server: Process!
    static let port = 18441
    static let manyBands = 25_000
    static let credentials = Credentials(accessKey: "testkey", secretKey: "testsecret12345")

    override class func setUp() {
        work = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("hugging-drive-tests-\(UUID().uuidString.prefix(8))")
        try! FileManager.default.createDirectory(at: work.appendingPathComponent("store/testbucket"),
                                                 withIntermediateDirectories: true)
        // A bucket with one folder of many small objects, made before the server starts: the
        // server caches its listings, so files added behind it later may not be seen.
        let many = work.appendingPathComponent("store/bandbucket/manybands")
        try! FileManager.default.createDirectory(at: many, withIntermediateDirectories: true)
        let piece = Data(count: 4096)
        for i in 0..<manyBands {
            FileManager.default.createFile(atPath: many.appendingPathComponent(String(i, radix: 16)).path,
                                           contents: piece)
        }
        // For testAnEmptyLeftoverCacheCopyDoesNotHideTheFile, in a bucket of its own for the same reason.
        let leftover = work.appendingPathComponent("store/leftoverbucket")
        try! FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
        var bytes = [UInt8](repeating: 0, count: 8 * 1_048_576)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        try! Data(bytes).write(to: leftover.appendingPathComponent("leftover.bin"))
        server = Process()
        server.executableURL = URL(fileURLWithPath: Shell.rclone!)
        server.arguments = ["serve", "s3", "--addr", "127.0.0.1:\(port)",
                            "--auth-key", "\(credentials.accessKey),\(credentials.secretKey)",
                            work.appendingPathComponent("store").path]
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        try! server.run()
        sleep(2)
    }

    override class func tearDown() {
        // No test may leave a mount running behind it.
        let leftovers = Shell.run("/bin/ps", ["-Axo", "command="]).output
            .split(separator: "\n").filter { $0.contains("nfsmount") && $0.contains(work.path) }
        XCTAssertEqual(leftovers.count, 0, "mounts left running: \(leftovers)")
        server.terminate()
        server.waitUntilExit()
        try? FileManager.default.removeItem(at: work)
    }

    var store: URL { Self.work.appendingPathComponent("store/testbucket") }

    func paths(_ name: String) -> DrivePaths {
        let base = Self.work.appendingPathComponent(name)
        return DrivePaths(root: base.appendingPathComponent("support"),
                          caches: base.appendingPathComponent("caches"),
                          logs: base.appendingPathComponent("logs"),
                          mounts: base.appendingPathComponent("mounts"))
    }

    func drive(_ name: String) -> Drive {
        Drive(name: name, namespace: "tester", bucket: "testbucket", cacheLimitGB: 1,
              endpoint: "http://127.0.0.1:\(Self.port)")
    }

    func engine(_ name: String, drive: Drive? = nil) throws -> DriveEngine {
        let engine = try DriveEngine(drive: drive ?? self.drive(name),
                                     credentials: Self.credentials, paths: paths(name))
        engine.writeBackSeconds = 1
        return engine
    }

    func wait(_ what: String, seconds: TimeInterval = 60, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline { usleep(200_000) }
        XCTAssertTrue(condition(), "timed out waiting for: \(what)")
    }

    func sha(_ url: URL) -> String {
        SHA256.hash(data: try! Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    func randomData(_ megabytes: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: megabytes * 1_048_576)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    // MARK: - Settings and secrets

    func testBucketNamesAreParsed() throws {
        XCTAssertEqual(try Drive.parseBucketID("alice/backups").namespace, "alice")
        XCTAssertEqual(try Drive.parseBucketID(" hf://buckets/alice/my-data ").bucket, "my-data")
        XCTAssertEqual(try Drive.parseBucketID("https://huggingface.co/buckets/Org/b.1").namespace, "Org")
        for bad in ["alice", "alice/", "/b", "a b/c", ""] {
            XCTAssertThrowsError(try Drive.parseBucketID(bad), bad)
        }
        XCTAssertEqual(Drive(name: "x", namespace: "My-Org", bucket: "b").resolvedEndpoint,
                       "https://my-org.s3.hf.co")
    }

    func testKeychainKeepsAndForgetsSecrets() throws {
        let keychain = Keychain(service: "com.contextlab.hugging-drive.tests")
        let store = DriveStore(paths: paths("keychain"), keychain: keychain)
        let drive = self.drive("keychain")
        defer { store.deleteSecrets(for: drive) }
        XCTAssertNil(store.credentials(for: drive))
        try store.saveCredentials(Credentials(accessKey: "HFAK-one", secretKey: "s1"), for: drive)
        try store.saveCredentials(Credentials(accessKey: "HFAK-two", secretKey: "s2"), for: drive)
        XCTAssertEqual(store.credentials(for: drive), Credentials(accessKey: "HFAK-two", secretKey: "s2"))
        try store.saveRecoveryKey("AAAAA-BBBBB", for: drive)
        XCTAssertEqual(store.recoveryKey(for: drive), "AAAAA-BBBBB")
        store.deleteSecrets(for: drive)
        XCTAssertNil(store.credentials(for: drive))
        XCTAssertNil(store.recoveryKey(for: drive))
    }

    func testRecoveryKeysAreRandomAndReadable() {
        let first = Keychain.generateRecoveryKey(), second = Keychain.generateRecoveryKey()
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(first.split(separator: "-").count, 8)
        XCTAssertNil(first.rangeOfCharacter(from: CharacterSet(charactersIn: "01OI")))
    }

    func testDriveListIsSavedWithoutSecrets() throws {
        let store = DriveStore(paths: paths("list"), keychain: Keychain(service: "com.contextlab.hugging-drive.tests"))
        XCTAssertEqual(store.load(), [])
        var drive = self.drive("list")
        drive.backup = BackupImage(volumeName: "List Backup", sizeGB: 500)
        try store.save([drive])
        XCTAssertEqual(store.load(), [drive])
        let text = try String(contentsOf: paths("list").root.appendingPathComponent("drives.json"))
        XCTAssertFalse(text.contains(Self.credentials.secretKey))
    }

    /// A backup the app paused stays paused across a restart, so it is resumed afterwards; and a
    /// list saved before this setting existed still loads.
    func testPausedBackupIsRememberedAcrossRestarts() throws {
        let paths = paths("paused")
        let store = DriveStore(paths: paths, keychain: Keychain(service: "com.contextlab.hugging-drive.tests"))
        var drive = self.drive("paused")
        drive.backup = BackupImage(volumeName: "Paused Backup", sizeGB: 500, sharePort: 4455)
        try store.save([drive])
        let file = paths.root.appendingPathComponent("drives.json")
        let before = try String(contentsOf: file)
        XCTAssertFalse(before.contains("pausedForUploads"))
        drive.backup?.pausedForUploads = true
        try store.save([drive])
        let again = DriveStore(paths: paths, keychain: Keychain(service: "com.contextlab.hugging-drive.tests"))
        XCTAssertEqual(again.load().first?.backup?.pausedForUploads, true)
        try before.write(to: file, atomically: true, encoding: .utf8)        // written by the earlier version
        XCTAssertEqual(again.load().first?.backup?.pausedForUploads, nil)
        XCTAssertEqual(again.load().first?.backup?.sharePort, 4455)
    }

    func testPrivateBucketIsNotReportedPublic() {
        // A real request to Hugging Face: a private or missing bucket answers 401.
        XCTAssertFalse(Privacy.isPubliclyReadable(namespace: "huggingface", bucket: "hugging-drive-no-such-bucket"))
    }

    func testLoginItemIsWrittenAndRemoved() throws {
        let item = LoginItem(directory: Self.work.appendingPathComponent("agents"))
        XCTAssertFalse(item.isEnabled)
        try item.enable(appBundle: URL(fileURLWithPath: "/Applications/Hugging Drive.app"))
        XCTAssertTrue(item.isEnabled)
        // launchd's own checker accepts the file.
        XCTAssertTrue(Shell.run("/usr/bin/plutil", ["-lint", item.plist.path]).succeeded)
        let saved = NSDictionary(contentsOf: item.plist)!
        XCTAssertEqual(saved["RunAtLoad"] as? Bool, true)
        XCTAssertTrue((saved["ProgramArguments"] as! [String]).contains("/Applications/Hugging Drive.app"))
        item.disable()
        XCTAssertFalse(item.isEnabled)
    }

    func testBackupPausesOnlyWhenDiskIsLowAndUploadsAreBehind() {
        let limit: Int64 = 20_000_000_000
        XCTAssertEqual(DiskGuard.pace(unsentBytes: 96_000_000, limitBytes: limit,
                                      freeBytes: 1_000_000_000, paused: false), .pause)
        XCTAssertEqual(DiskGuard.pace(unsentBytes: 0, limitBytes: limit,
                                      freeBytes: 1_000_000_000, paused: false), .keep)
        XCTAssertEqual(DiskGuard.pace(unsentBytes: 4_000_000_000, limitBytes: limit,
                                      freeBytes: 80_000_000_000, paused: false), .keep)
        XCTAssertGreaterThan(DiskGuard.freeBytes(at: Self.work), 0)
    }

    /// Free space is read anew each time. Foundation caches resource values on a URL, and the app
    /// asks through the same stored URL every 3 s: the figure stayed at its first value, so the
    /// low-space pause never fired (2026-12-14 04:07, 19 GB free by `df`, no pause; 04:19 failed).
    func testFreeSpaceIsReadAnewThroughTheSameURL() throws {
        let folder = Self.work.appendingPathComponent("free")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let before = DiskGuard.freeBytes(at: folder)
        let file = folder.appendingPathComponent("fill.bin")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        let chunk = randomData(64)
        for _ in 0..<32 { handle.write(chunk) }                 // 2 GiB that cannot be shared
        try handle.synchronize(); try handle.close()
        defer { try? FileManager.default.removeItem(at: file) }
        let after = DiskGuard.freeBytes(at: folder)             // the same URL value as before
        XCTAssertLessThan(after, before - 1_000_000_000,
                          "free space read through the same URL did not drop after writing 2 GiB: \(before) -> \(after)")
    }

    /// The pause decisions near low space are written down, so a pause that did not happen can be
    /// traced (2026-12-14 02:27: 13.8 GB free, the backup went on, nothing said why).
    func testPaceDecisionsAreWrittenToARealLog() throws {
        let line = PaceLog.decisionLine(decision: .pause, freeBytes: 18_500_000_000, unsentBytes: 3_870_000_000,
                                        limitBytes: 50_000_000_000, paused: false)
        XCTAssertEqual(line, "pause: free 18.5 GB, unsent 3.87 GB, cache limit 50 GB, paused before: no")
        let log = Self.work.appendingPathComponent("pace/backup-pace.log")
        PaceLog.write(to: log, line)
        PaceLog.write(to: log, "stopbackup sent; Time Machine now: still running")
        let text = try String(contentsOf: log, encoding: .utf8)
        let lines = text.split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines[0].hasSuffix(" " + line), String(lines[0]))
        XCTAssertTrue(lines[1].hasSuffix(" stopbackup sent; Time Machine now: still running"))
        // Each line starts with the local time, to the second, to line up with Time Machine's log.
        XCTAssertNotNil(lines[0].range(of: #"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} "#, options: .regularExpression))
    }

    /// Hugging Face took ~8-15 MB/s while Time Machine wrote 40-60 MB/s: unsent data grew to
    /// 397 GB against a 20 GB cache limit and the backup failed (2026-12-09). Unsent data
    /// counts against the drive's cache limit.
    func testBackupPausesWhenUnsentDataNearsTheCacheLimitAndResumesWhenItDrains() {
        let limit: Int64 = 20_000_000_000, plenty: Int64 = 500_000_000_000
        func pace(_ unsent: Int64, paused: Bool, free: Int64 = plenty) -> BackupPace {
            DiskGuard.pace(unsentBytes: unsent, limitBytes: limit, freeBytes: free, paused: paused)
        }
        XCTAssertEqual(pace(14_000_000_000, paused: false), .keep)
        XCTAssertEqual(pace(15_000_000_000, paused: false), .pause)       // 75% of the limit
        XCTAssertEqual(pace(397_000_000_000, paused: false), .pause)
        // Paused: wait for the backlog to fall to half the limit, not just under 75%,
        // so each restart of Time Machine buys a real stretch of copying.
        XCTAssertEqual(pace(15_000_000_000, paused: true), .pause)        // Time Machine may restart itself
        XCTAssertEqual(pace(12_000_000_000, paused: true), .keep)
        XCTAssertEqual(pace(10_000_000_000, paused: true), .resume)
        XCTAssertEqual(pace(0, paused: true), .resume)
        XCTAssertEqual(pace(0, paused: true, free: 1_000_000_000), .keep)  // disk still low
        XCTAssertEqual(pace(0, paused: false), .keep)
    }

    /// 2026-12-13 21:57: with about 11.8 GB free macOS purged space "to Desirable" (its goal
    /// about 14.8 GB free), removed the running backup's local reference snapshot and Time
    /// Machine failed the backup after 39 min. The drive's cache was 61 GB, 13.35 GB of it
    /// unsent. The app pauses before macOS's ~15 GB, at 20 GB, and goes on only at 25 GB, so
    /// it does not stop and start the backup at one level.
    func testBackupPausesBeforeMacOSPurgesSpaceAndGoesOnWithRoomToSpare() {
        let limit: Int64 = 50_000_000_000, unsent: Int64 = 1_000_000_000
        func pace(_ free: Int64, paused: Bool, unsent: Int64 = unsent) -> BackupPace {
            DiskGuard.pace(unsentBytes: unsent, limitBytes: limit, freeBytes: free, paused: paused)
        }
        XCTAssertEqual(DiskGuard.pauseBelowFreeBytes, 20_000_000_000)
        XCTAssertEqual(DiskGuard.resumeFreeBytes, 25_000_000_000)
        XCTAssertEqual(pace(11_800_000_000, paused: false, unsent: 13_350_000_000), .pause)   // the failure
        XCTAssertEqual(pace(19_999_999_999, paused: false), .pause)
        XCTAssertEqual(pace(20_000_000_000, paused: false), .keep)
        XCTAssertEqual(pace(24_000_000_000, paused: false), .keep)
        // Paused: no going on between 20 and 25 GB free.
        XCTAssertEqual(pace(19_000_000_000, paused: true), .pause)
        XCTAssertEqual(pace(20_000_000_000, paused: true), .keep)
        XCTAssertEqual(pace(24_999_999_999, paused: true), .keep)
        XCTAssertEqual(pace(25_000_000_000, paused: true), .resume)
        // Enough space, but the unsent-bytes rule still holds the backup.
        XCTAssertEqual(pace(30_000_000_000, paused: true, unsent: 30_000_000_000), .keep)
        XCTAssertEqual(pace(30_000_000_000, paused: true, unsent: 25_000_000_000), .resume)
        XCTAssertEqual(pace(30_000_000_000, paused: false, unsent: 37_500_000_000), .pause)
        // Nothing unsent: all of the cache can be evicted, so space is short for other reasons
        // and stopping the backup gives none back; a paused one still waits for 25 GB.
        XCTAssertEqual(pace(15_000_000_000, paused: false, unsent: 0), .keep)
        XCTAssertEqual(pace(15_000_000_000, paused: true, unsent: 0), .keep)
        XCTAssertEqual(pace(26_000_000_000, paused: true, unsent: 0), .resume)
    }

    /// 2027-01-02 10:08: paused at 19 GB free with the cache on its own volume, where it gives space back
    /// by itself, and then waiting for 25 GB. There a backup goes on down to 16 GB and from 20 GB.
    func testCacheOnItsOwnVolumeLetsTheBackupGoOnWithLessSpace() {
        func pace(_ free: Int64, paused: Bool) -> BackupPace {
            DiskGuard.pace(unsentBytes: 20_000_000, limitBytes: 10_000_000_000, freeBytes: free, paused: paused, ownVolume: true)
        }
        XCTAssertEqual(pace(19_000_000_000, paused: false), .keep)
        XCTAssertEqual(pace(16_000_000_000, paused: false), .keep)
        XCTAssertEqual(pace(15_999_999_999, paused: false), .pause)
        XCTAssertEqual(pace(19_999_999_999, paused: true), .keep)
        XCTAssertEqual(pace(20_000_000_000, paused: true), .resume)
    }

    /// 2026-12-31 04:51: another program's swap took free space from 44.8 to 8.4 GB in 25 s and gave it
    /// back in 20 s more. The app stopped a backup at 84 %, which then had hours of checking to repeat.
    func testAShortDipInFreeSpaceDoesNotStopTheBackup() {
        func pace(_ free: Int64, lowFor: TimeInterval) -> BackupPace {
            DiskGuard.pace(unsentBytes: 10_360_000_000, limitBytes: 34_000_000_000, freeBytes: free, paused: false, lowFor: lowFor)
        }
        XCTAssertEqual(pace(17_800_000_000, lowFor: 0), .keep)
        XCTAssertEqual(pace(8_400_000_000, lowFor: 20), .keep)
        XCTAssertEqual(pace(8_400_000_000, lowFor: DiskGuard.dipSeconds), .pause)     // it stayed low
        XCTAssertEqual(pace(4_900_000_000, lowFor: 0), .pause)                        // nearly full: at once
        // Too much unsent has nothing to do with the dip.
        XCTAssertEqual(DiskGuard.pace(unsentBytes: 30_000_000_000, limitBytes: 34_000_000_000, freeBytes: 100_000_000_000,
                                      paused: false, lowFor: 0), .pause)
    }

    /// Waiting for a tool on the main thread must not run other main-thread work: the window asked
    /// `tmutil` something while it was drawn, was changed in the middle of its layout, and the app
    /// crashed in there (2026-12-24 16:28, 2026-12-31 04:52).
    func testWaitingForAToolRunsNothingElseOnTheMainThread() {
        XCTAssertTrue(Thread.isMainThread)
        var ran = false
        DispatchQueue.main.async { ran = true }
        XCTAssertTrue(Shell.run("/bin/sleep", ["0.5"]).succeeded)
        XCTAssertFalse(ran)
        DispatchQueue.main.async { ran = true }
        XCTAssertTrue(Shell.run("/bin/sleep", ["0.5"], timeout: 5).succeeded)
        XCTAssertFalse(ran)
    }

    /// The cache limit used at mount fits the disk: the chosen limit, or what leaves 45 GB free
    /// counting what the drive's cache already holds, never under 10 GB.
    /// Space the cache gives up during a backup does not come back (the local snapshot keeps it), so
    /// the limit must settle and not follow itself down (2026-12-31: 43 GB to 10 GB in 50 minutes).
    func testCacheLimitSettlesWhenGivingUpCacheFreesNothing() {
        let gb: Int64 = 1_000_000_000
        var cached = 43 * gb
        for _ in 0..<200 {
            cached = min(cached, DiskGuard.fitCache(chosenGB: 50, freeBytes: 44 * gb, cachedBytes: cached).limitBytes)
        }
        XCTAssertEqual(cached, 25 * gb)
        // Other programs really take the space: then the cache does shrink, down to the floor.
        XCTAssertEqual(DiskGuard.fitCache(chosenGB: 50, freeBytes: 18 * gb, cachedBytes: 25 * gb).limitGB, 18)
        XCTAssertEqual(DiskGuard.fitCache(chosenGB: 50, freeBytes: 12 * gb, cachedBytes: 18 * gb).limitGB, 10)
    }

    /// During a backup the limit holds at 25 GB also when little is free; before, 25 GB free took it to
    /// 10 GB and all writes stopped (2026-12-31 15:51). Without a backup it still makes room.
    func testCacheLimitHoldsDuringABackupWithLittleSpace() {
        let gb: Int64 = 1_000_000_000
        func settle(from start: Int, backup: Bool) -> Int {
            var limit = start, cached = Int64(start) * gb
            for free in [25, 24, 19, 24, 23, 24, 23, 24, 23, 24, 23, 24, 23, 24, 23, 24, 23, 24, 23, 24] as [Int64] {
                limit = DiskGuard.fitCache(chosenGB: 50, freeBytes: free * gb, cachedBytes: cached,
                                           inUseGB: backup ? limit : nil).limitGB
                cached = min(cached, Int64(limit) * gb)
            }
            return limit
        }
        XCTAssertEqual(settle(from: 25, backup: true), 25)
        XCTAssertEqual(settle(from: 40, backup: true), 25)
        XCTAssertEqual(settle(from: 25, backup: false), 10)
        // A backup that began with a small cache does not get one the disk has no room for.
        XCTAssertEqual(settle(from: 12, backup: true), 12)
        XCTAssertEqual(DiskGuard.fitCache(chosenGB: 5, freeBytes: 0, cachedBytes: 0, inUseGB: 5).limitGB, 5)
    }

    func testABackupIsKnownAsOursWithoutAskingTimeMachine() {
        var asked = 0
        XCTAssertTrue(TimeMachine.isOurs(running: "A", known: "A") { asked += 1; return nil })
        XCTAssertEqual(asked, 0)
        XCTAssertTrue(TimeMachine.isOurs(running: "B", known: "A") { asked += 1; return "B" })   // set up again
        XCTAssertFalse(TimeMachine.isOurs(running: "C", known: "A") { asked += 1; return "A" })
        XCTAssertFalse(TimeMachine.isOurs(running: nil, known: nil) { asked += 1; return nil })
        XCTAssertEqual(asked, 2)
    }

    func testCacheLimitFitsTheFreeSpaceAtMount() {
        let gb: Int64 = 1_000_000_000
        func fit(_ chosen: Int, free: Int64, cached: Int64 = 0) -> CacheFit {
            DiskGuard.fitCache(chosenGB: chosen, freeBytes: free, cachedBytes: cached)
        }
        // Plenty of space: the chosen limit.
        XCTAssertEqual(fit(50, free: 500 * gb).limitGB, 50)
        XCTAssertFalse(fit(50, free: 500 * gb).limited)
        XCTAssertEqual(fit(50, free: 95 * gb).limitGB, 50)
        // Room for more than 25 GB of cache: 63 GB free + 12 GB already cached - 45 GB reserve.
        XCTAssertEqual(fit(50, free: 63 * gb, cached: 12 * gb).limitGB, 30)
        // Tight: up to 25 GB of cache, only 25 GB must stay free: 31 GB free + 12 GB cached - 25 GB.
        let tight = fit(50, free: 31 * gb, cached: 12 * gb)
        XCTAssertEqual(tight, CacheFit(chosenGB: 50, limitGB: 18, freeBytes: 31 * gb, cachedBytes: 12 * gb))
        XCTAssertTrue(tight.limited)
        XCTAssertEqual(tight.limitBytes, 18 * gb)
        XCTAssertEqual(fit(50, free: 31 * gb + 900_000_000, cached: 12 * gb).limitGB, 18)   // whole GB, down
        // Floor: never under 10 GB, however little is free.
        XCTAssertEqual(fit(50, free: 20 * gb).limitGB, 10)
        XCTAssertEqual(fit(50, free: 0).limitGB, 10)
        // A chosen limit under the floor stays as chosen.
        XCTAssertEqual(fit(1, free: 0).limitGB, 1)
        XCTAssertFalse(fit(1, free: 0).limited)
        // rclone counts a partly read 8 MiB band as the range it read, while it takes 8 MiB on
        // disk: 68.3 GB on disk, 50.1 GB counted, 16.9 GB free, and the backup stayed paused
        // (2026-12-14 07:51-08:38). The drive's limit is what the cache takes on disk; rclone is
        // given the same in its own count: 40 GB on disk is 29.3 GB counted, 45 GB then free.
        let counted = DiskGuard.fitCache(chosenGB: 50, freeBytes: 16_900_000_000, cachedBytes: 68_300_000_000,
                                         countedBytes: 50_100_000_000)
        XCTAssertEqual(counted.limitGB, 40)
        XCTAssertEqual(Double(counted.rcloneLimitBytes), 29_341_000_000, accuracy: 1_000_000)
        // 63 GB free, 2.45 GB on disk, 1.13 GB counted (as on 2026-12-14 15:38). 25 GB fits; rclone's
        // limit stays above what it counts, so it empties nothing while the cache is under it.
        let small = DiskGuard.fitCache(chosenGB: 50, freeBytes: 63 * gb, cachedBytes: 2_450_000_000, countedBytes: 1_130_000_000)
        XCTAssertEqual(small.limitGB, 25)
        XCTAssertGreaterThan(small.rcloneLimitBytes, 9 * gb)
        // Counted as on disk, or nothing counted yet: the same number.
        XCTAssertEqual(DiskGuard.fitCache(chosenGB: 50, freeBytes: 500 * gb, cachedBytes: 8 * gb, countedBytes: 8 * gb).rcloneLimitBytes, 50 * gb)
        XCTAssertEqual(DiskGuard.fitCache(chosenGB: 50, freeBytes: 500 * gb, cachedBytes: 8 * gb, countedBytes: 0).rcloneLimitBytes, 50 * gb)
        XCTAssertEqual(fit(50, free: 500 * gb).rcloneLimitBytes, 50 * gb)
        // The floor is on disk as well: 10 GB, which rclone counts as 5 here.
        let floor = DiskGuard.fitCache(chosenGB: 50, freeBytes: 0, cachedBytes: 20 * gb, countedBytes: 10 * gb)
        XCTAssertEqual(floor.limitGB, 10)
        XCTAssertEqual(floor.rcloneLimitBytes, 5 * gb)
        // What the cache holds already counts as room: 2026-12-13, 61 GB cached, ~12 GB free.
        XCTAssertEqual(fit(50, free: 12 * gb, cached: 61 * gb).limitGB, 28)
        XCTAssertEqual(fit(50, free: 34 * gb, cached: 61 * gb).limitGB, 50)
        // The drive's write backlog is half the limit in use.
        XCTAssertEqual(DriveEngine.writeBacklog(limitGB: 18), 9 * gb)
    }

    /// The share's log outlives a restart of the share: it was deleted with the server's own folder at
    /// each start, and with it what smbd said when Time Machine's connection broke (2026-12-14 14:50).
    /// Seen 2026-12-18: Homebrew upgraded Samba (4.25.3 to 4.25.4) under the running share. The
    /// old server kept listening and refused every connection for 26 h. The server must count
    /// as down once the file it was started from is gone, as after such an upgrade.
    func testAShareWhoseSambaWasReplacedOnDiskCountsAsDown() throws {
        // What Homebrew does, with real files: sbin/smbd is a link into Cellar/<version>.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hd-brew-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("Cellar/samba/4.25.3/sbin"), new = root.appendingPathComponent("Cellar/samba/4.25.4/sbin")
        let link = root.appendingPathComponent("sbin/smbd")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: old.appendingPathComponent("smbd"))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: old.appendingPathComponent("smbd"))
        let startedFrom = ShareServer.realProgram(of: link.path)
        XCTAssertTrue(startedFrom.hasSuffix("Cellar/samba/4.25.3/sbin/smbd"), startedFrom)
        XCTAssertFalse(ShareServer.programGone(startedFrom))
        // The upgrade: new version, link moved, old version removed.
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: new.appendingPathComponent("smbd"))
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: new.appendingPathComponent("smbd"))
        try FileManager.default.removeItem(at: root.appendingPathComponent("Cellar/samba/4.25.3"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: link.path), "the link still leads to a server")
        XCTAssertTrue(ShareServer.programGone(startedFrom), "but not to the one that is running")

        // The real server on this Mac: running, from a file that exists.
        guard ShareServer.isInstalled else { throw XCTSkip("Samba is not installed") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hd-share-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let server = try ShareServer(folder: folder, port: ShareServer.freePort(from: 4700), password: ShareServer.generatePassword())
        XCTAssertFalse(server.programReplaced, "not started yet")
        try server.start()
        defer { server.stop() }
        XCTAssertEqual(server.startedFrom, ShareServer.realProgram(of: try XCTUnwrap(ShareServer.smbdPath)))
        XCTAssertFalse(server.programReplaced)
        XCTAssertTrue(server.isRunning)
        server.stop()
        XCTAssertNil(server.startedFrom)
        XCTAssertFalse(server.isRunning)
    }

    /// The Mac's SMB client gives up a send after 5 s. While the share's smbd waits on a slow file call
    /// it reads nothing, and with Samba's default of 8192 credits (512 MB of unanswered requests) a
    /// large write then stops partway: smbd logs "ignore NBT[..] msg", answers nothing more, and the
    /// Mac drops the session 45 s later (Time Machine RESULT 26, 2026-12-18 01:31 and 2026-12-20
    /// 00:56). scripts/smb-stress.py reproduces it with stalls of 6.5 s and more; with 128 credits
    /// and 1 MB writes it did not happen in stalls of 6.5, 9 and 20 s. The limits are read back from
    /// the configuration the real server wrote, through Samba's own testparm.
    func testShareLimitsWhatTheMacMaySendUnanswered() throws {
        let port = ShareServer.freePort(from: 14715)
        let server = try ShareServer(folder: Self.work.appendingPathComponent("credit-folder"), port: port,
                                     password: ShareServer.generatePassword(),
                                     logs: Self.work.appendingPathComponent("credit-logs"))
        try server.start()
        defer { server.stop(); try? FileManager.default.removeItem(at: server.directory) }
        XCTAssertTrue(server.isRunning)
        let testparm = try XCTUnwrap(Shell.find("testparm"), "Samba's testparm is not installed")
        let conf = server.directory.appendingPathComponent("smb.conf").path
        for (name, value) in [("smb2 max credits", "128"), ("smb2 max write", "1048576"),
                              ("socket options", "TCP_NODELAY SO_RCVBUF=7340032")] {
            let out = Pipe()
            let run = Process()
            run.executableURL = URL(fileURLWithPath: testparm)
            run.arguments = ["-s", "--suppress-prompt", "--parameter-name", name, conf]
            run.standardOutput = out; run.standardError = Pipe()
            try run.run(); run.waitUntilExit()
            let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            XCTAssertEqual(text.trimmingCharacters(in: .whitespacesAndNewlines), value, name)
        }
    }

    func testShareLogSurvivesARestart() throws {
        let port = ShareServer.freePort(from: 14655)
        let logs = Self.work.appendingPathComponent("share-logs")
        let server = try ShareServer(folder: Self.work.appendingPathComponent("share-folder"), port: port,
                                     password: ShareServer.generatePassword(), logs: logs)
        defer { server.stop(); try? FileManager.default.removeItem(at: server.directory) }
        func starts() throws -> Int {
            try FileManager.default.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix("log") }          // smbd also makes a "cores" folder here
                .map { try String(contentsOf: $0, encoding: .utf8).components(separatedBy: " started.").count - 1 }.reduce(0, +)
        }
        try server.start()
        XCTAssertEqual(try starts(), 1)
        server.stop()
        try server.start()
        XCTAssertEqual(try starts(), 2, "the log of the first run is gone")
    }

    /// The share names each file operation that takes long, so a connection Time Machine drops after
    /// 30 s without an answer (2026-12-14 19:06:35) leaves the operation and file it waited for. The
    /// app's threshold is 5 s; here it is 1 ms, so ordinary writes through a real mount are reported.
    func testShareLogsSlowFileOperations() throws {
        XCTAssertEqual(ShareServer.defaultSlowOperationMilliseconds, 5000)
        let port = ShareServer.freePort(from: 14675)
        let logs = Self.work.appendingPathComponent("slow-logs")
        let password = ShareServer.generatePassword()
        let server = try ShareServer(folder: Self.work.appendingPathComponent("slow-folder"), port: port,
                                     password: password, logs: logs)
        server.slowOperationMilliseconds = 1
        try server.start()
        defer { server.stop(); try? FileManager.default.removeItem(at: server.directory) }
        let mount = Self.work.appendingPathComponent("slow-mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let connected = Shell.run("/sbin/mount_smbfs", ["-o", "nobrowse",
            "//\(server.account):\(password)@127.0.0.1:\(port)/\(server.share)", mount.path])
        XCTAssertTrue(connected.succeeded, connected.error)
        try Data(count: 1 << 20).write(to: mount.appendingPathComponent("written.bin"))
        XCTAssertEqual(Shell.run("/sbin/umount", [mount.path]).succeeded, true)
        let log = try String(contentsOf: logs.appendingPathComponent("log.samba-dot-org-smbd"), encoding: .utf8)
        XCTAssertTrue(log.contains("took unexpectedly long"), "no slow operation reported:\n\(log.suffix(1500))")
    }

    /// Bytes the drive's cache folder takes on disk, as the fit counts them, files in subfolders too.
    func testCacheBytesOnDiskAreCounted() throws {
        let folder = Self.work.appendingPathComponent("counted/vfs/bucket")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try randomData(3).write(to: folder.appendingPathComponent("a.bin"))
        try randomData(2).write(to: folder.deletingLastPathComponent().appendingPathComponent("b.bin"))
        let counted = DiskGuard.bytesOnDisk(in: Self.work.appendingPathComponent("counted"))
        XCTAssertGreaterThanOrEqual(counted, 5 * 1_048_576)
        XCTAssertLessThan(counted, 6 * 1_048_576)
        XCTAssertEqual(DiskGuard.bytesOnDisk(in: Self.work.appendingPathComponent("no-such-folder")), 0)
    }

    /// A real mount: rclone runs with the limit fitted to this Mac's free space, and with half
    /// of it as the write backlog, while the drive keeps the limit that was chosen.
    func testMountUsesTheCacheLimitFittedToTheDisk() throws {
        let name = "fitted"
        var chosen = drive(name)
        chosen.cacheLimitGB = 500
        let engine = try engine(name, drive: chosen)
        // Something already in the drive's cache folder counts as room.
        let cache = paths(name).cache(for: chosen)
        let files = cache.appendingPathComponent("vfs")
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        try randomData(8).write(to: files.appendingPathComponent("left-over.bin"))
        // rclone's list of NFS handles is not cache its limit can empty (551,000 files, 2.3 GB on
        // 2026-12-14): not room, and not counted.
        let handles = cache.appendingPathComponent("serve-nfs-handle-cache-disk")
        try FileManager.default.createDirectory(at: handles, withIntermediateDirectories: true)
        try randomData(16).write(to: handles.appendingPathComponent("left-over.bin"))
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        let fit = try XCTUnwrap(engine.cacheFit)
        XCTAssertEqual(engine.drive.cacheLimitGB, 500)
        XCTAssertEqual(fit.chosenGB, 500)
        XCTAssertGreaterThanOrEqual(fit.cachedBytes, 8 * 1_048_576)
        XCTAssertLessThan(fit.cachedBytes, 16 * 1_048_576)
        XCTAssertEqual(fit, DiskGuard.fitCache(chosenGB: 500, freeBytes: fit.freeBytes, cachedBytes: fit.cachedBytes))
        XCTAssertEqual(Double(fit.freeBytes), Double(DiskGuard.freeBytes(at: cache)), accuracy: 2_000_000_000)
        print("cache fit: \(fit)")
        // rclone is started with these numbers...
        let command = try XCTUnwrap(Shell.run("/bin/ps", ["-Axo", "command="]).output.split(separator: "\n")
            .first { $0.contains("nfsmount") && $0.contains(engine.mountPoint.path) })
        XCTAssertTrue(command.contains("--vfs-cache-max-size \(fit.limitBytes)B"), String(command))
        XCTAssertTrue(command.contains("--vfs-write-backlog \(fit.limitBytes / 2)B"), String(command))
        // A connection that went silent (after a sleep) is given up after seconds, not minutes:
        // scripts/stalled-connection-test.sh measures the stall with and without this.
        XCTAssertTrue(command.contains("--timeout \(DriveEngine.silentConnectionSeconds)s"), String(command))
        XCTAssertEqual(DriveEngine.silentConnectionSeconds, 15)
        // ...and runs with them, as it reports them. rclone reads a decimal byte count a little
        // inexactly (seen 2026-12-13: "10000000000B" -> 9,999,757,606), so within 0.01%.
        let options = try XCTUnwrap(engine.runningOptions())
        let vfs = try XCTUnwrap(options["vfs"] as? [String: Any])
        let maxSize = try XCTUnwrap((vfs["CacheMaxSize"] as? NSNumber)?.doubleValue)
        let backlog = try XCTUnwrap((vfs["WriteBacklog"] as? NSNumber)?.doubleValue)
        XCTAssertEqual(maxSize, Double(fit.limitBytes), accuracy: Double(fit.limitBytes) * 0.0001)
        XCTAssertEqual(backlog, Double(fit.limitBytes / 2), accuracy: Double(fit.limitBytes) * 0.0001)
        // No free-space limit: with other use keeping this Mac near 25 GB free, rclone's
        // --vfs-cache-min-free-space 25 GB emptied the whole cache (4 GB at 14:08, 0 at 14:44),
        // every piece Time Machine touched came from the bucket, and two backups failed
        // (2026-12-14 14:11 and 14:50). The app fits the size limit instead (refitCache).
        XCTAssertFalse(command.contains("--vfs-cache-min-free-space"), String(command))
    }

    /// `tmutil status` during a real backup into a bucket (2026-12-09 13:44).
    static let copyingStatus = """
    Backup session status:
    {
        BackupPhase = Copying;
        ClientID = "com.apple.backupd";
        DateOfStateChange = "2026-12-09 15:47:38 +0000";
        DestinationID = "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70";
        DestinationMountPoint = "/Volumes/Backups of hypernet 12";
        FirstBackup = 1;
        FractionOfProgressBar = "0.9";
        Progress =     {
            Percent = "0.3360381892822079";
            TimeRemaining = "20213.20112705596";
            "_raw_Percent" = "0.3360381892822079";
            "_raw_totalBytes" = 1525227376640;
            bytes = 252928831488;
            files = 2792954;
            totalBytes = 1525227376640;
            totalFiles = 13700729;
        };
        Running = 1;
        attemptOptions = 18;
    }
    """

    func testTimeMachineProgressIsReadFromItsStatus() {
        let status = TimeMachineStatus(parsing: Self.copyingStatus)
        XCTAssertTrue(status.running)
        XCTAssertEqual(status.phase, "Copying")
        XCTAssertEqual(status.phaseLabel, "Copying files")
        XCTAssertEqual(status.destinationID, "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70")
        XCTAssertEqual(status.fraction ?? 0, 0.3360381892822079, accuracy: 1e-12)
        XCTAssertEqual(status.secondsRemaining ?? 0, 20213.20112705596, accuracy: 1e-6)
        XCTAssertEqual(status.bytes, 252_928_831_488)
        XCTAssertEqual(status.totalBytes, 1_525_227_376_640)
        XCTAssertEqual(status.files, 2_792_954)
        XCTAssertEqual(status.totalFiles, 13_700_729)

        // Before copying there is no Progress block: no fraction, no counts.
        let checking = TimeMachineStatus(parsing: """
        Backup session status:
        {
            BackupPhase = HealthCheckFsck;
            ClientID = "com.apple.backupd";
            DestinationID = "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70";
            Percent = "-1";
            Running = 1;
        }
        """)
        XCTAssertTrue(checking.running)
        // After the quick check (0.1 s) Time Machine spends 10-30 min opening the disk under this
        // phase name (2026-12-11); only a full check (fsck_apfs -n) is really checking.
        XCTAssertEqual(checking.phaseLabel, "Opening the backup disk")
        var full = checking
        full.fullCheck = true
        XCTAssertEqual(full.phaseLabel, "Checking the whole backup disk (this can take hours)")
        // Process lines as ps printed them on 2026-12-10 and 2026-12-11.
        XCTAssertTrue(TimeMachineStatus.fullCheckRunning(processes: "/usr/libexec/diskimagesiod\n/sbin/fsck_apfs -n -x /dev/rdisk15\n"))
        XCTAssertTrue(TimeMachineStatus.fullCheckRunning(processes: "/sbin/fsck_apfs -n -l /dev/disk15s1"))
        XCTAssertFalse(TimeMachineStatus.fullCheckRunning(processes: "/sbin/fsck_apfs -q -x /dev/rdisk15"))
        XCTAssertFalse(TimeMachineStatus.fullCheckRunning(processes: "/bin/zsh -c grep fsck_apfs -n log.txt"))
        // And the real process list of this Mac parses.
        _ = TimeMachineStatus.fullCheckRunning(processes: Shell.run("/bin/ps", ["-axo", "args="]).output)
        XCTAssertNil(checking.fraction)
        XCTAssertNil(checking.secondsRemaining)
        XCTAssertNil(checking.totalFiles)

        let idle = TimeMachineStatus(parsing: """
        Backup session status:
        {
            ClientID = "com.apple.backupd";
            Percent = "-1";
            Running = 0;
        }
        """)
        XCTAssertFalse(idle.running)
        XCTAssertNil(idle.destinationID)
        XCTAssertNil(idle.fraction)

        // The real tool, on this Mac: whatever it says must parse without trouble.
        let live = TimeMachineStatus.current()
        if !live.running { XCTAssertNil(live.fraction) }
    }

    func testTimeLeftIsEstimatedFromTheRateSoFar() {
        let start = Date(timeIntervalSince1970: 1_000)
        var estimate = RateEstimate(at: start, done: 100)
        XCTAssertNil(estimate.secondsRemaining(at: start.addingTimeInterval(2), done: 120, total: 1_000))  // too soon
        // 600 more in 60 s is 10 a second: 300 left is 30 s.
        XCTAssertEqual(estimate.secondsRemaining(at: start.addingTimeInterval(60), done: 700, total: 1_000) ?? 0,
                       30, accuracy: 0.001)
        XCTAssertNil(estimate.secondsRemaining(at: start.addingTimeInterval(60), done: 100, total: 1_000))  // no progress
        XCTAssertEqual(estimate.secondsRemaining(at: start.addingTimeInterval(60), done: 1_000, total: 1_000), 0)
        // A count that goes backwards (rclone started over) starts the estimate again.
        estimate.restartIfBehind(at: start.addingTimeInterval(70), done: 5)
        XCTAssertNil(estimate.secondsRemaining(at: start.addingTimeInterval(72), done: 25, total: 1_000))
        XCTAssertEqual(estimate.secondsRemaining(at: start.addingTimeInterval(80), done: 105, total: 1_005) ?? 0,
                       90, accuracy: 0.001)

        XCTAssertEqual(RateEstimate.text(seconds: 20_213), "5 hr, 37 min")   // 5:36:53
        XCTAssertEqual(RateEstimate.text(seconds: 125), "2 min, 5 sec")
        XCTAssertEqual(RateEstimate.text(seconds: 0), "less than a minute")
        XCTAssertEqual(RateEstimate.text(seconds: 40), "less than a minute")
    }

    func testTimeMachineDestinationAndRunningBackupAreReadFromItsOutput() {
        let info = """
        ====================================================
        Name          : TMBackup
        Kind          : Network
        URL           : smb://USER@ChamNAS%28TimeMachine%29._smb._tcp.local./TMBackup
        ID            : 48C9984F-F826-4ED6-9A98-93A6FFD55DE2
        ====================================================
        Name          : array
        Kind          : Local
        ID            : 4E599D0F-89B8-4E68-A015-EECDA6B159A6
        > ==================================================
        Name          : hd4455
        Kind          : Network
        URL           : smb://USER@127.0.0.1:4455/hd4455
        ID            : 5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70
        """
        XCTAssertEqual(TimeMachine.destinationID(in: info, port: 4455, share: "hd4455"),
                       "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70")
        XCTAssertNil(TimeMachine.destinationID(in: info, port: 4456, share: "hd4456"))
        let running = """
        Backup session status:
        {
            BackupPhase = Copying;
            ClientID = "com.apple.backupd";
            DestinationID = "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70";
            Running = 1;
        }
        """
        XCTAssertEqual(TimeMachine.runningDestinationID(in: running), "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70")
        let idle = """
        Backup session status:
        {
            ClientID = "com.apple.backupd";
            Percent = "-1";
            Running = 0;
        }
        """
        XCTAssertNil(TimeMachine.runningDestinationID(in: idle))
    }

    func testKeysAreCheckedBeforeADriveIsAdded() throws {
        XCTAssertTrue(try DriveEngine.canOpen(drive("check"), with: Self.credentials))
        XCTAssertFalse(try DriveEngine.canOpen(drive("check"),
                                               with: Credentials(accessKey: "nope", secretKey: "nope")))
    }

    // MARK: - Mounting

    func testMountWriteReadUnmount() throws {
        let engine = try engine("basic")
        var states: [DriveState] = []
        engine.onStateChange = { states.append($0) }
        engine.start()
        wait("mount") { engine.isMounted && engine.state == .mounted }
        let file = engine.mountPoint.appendingPathComponent("basic-note.txt")
        try "kept in the bucket".write(to: file, atomically: false, encoding: .utf8)
        wait("upload") { FileManager.default.fileExists(atPath: self.store.appendingPathComponent("basic-note.txt").path) }
        wait("queue empty") { engine.uploadStatus()?.pending == 0 }
        XCTAssertEqual(try String(contentsOf: store.appendingPathComponent("basic-note.txt")), "kept in the bucket")
        engine.stop()
        XCTAssertFalse(engine.isMounted)
        XCTAssertEqual(engine.state, .stopped)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        XCTAssertTrue(states.contains(.connecting) && states.contains(.mounted))
    }

    func testWrongKeysNeverMountAndNeverCrash() throws {
        let engine = try DriveEngine(drive: drive("wrongkeys"),
                                     credentials: Credentials(accessKey: "nope", secretKey: "nope"),
                                     paths: paths("wrongkeys"))
        engine.start()
        sleep(6)
        // rclone mounts lazily, so the mount may exist; but nothing can be listed or written.
        if engine.isMounted {
            let file = engine.mountPoint.appendingPathComponent("x.txt")
            try? "x".write(to: file, atomically: false, encoding: .utf8)
            sleep(3)
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.appendingPathComponent("x.txt").path))
        }
        engine.stop()
        XCTAssertFalse(engine.isMounted)
    }

    /// The cache limit guard needs the bytes not yet in the bucket, not the cache's size:
    /// files already uploaded stay in the cache until the cleaner needs their room.
    /// Copy 96 MB onto a drive whose upload runs at 4 MB/s, and see how far the cache runs ahead.
    /// Returns the seconds the copy took and the most that was waiting to upload meanwhile.
    func copyWhileUploadIsSlow(_ name: String, backlog: Int64?) throws -> (seconds: Double, mostUnsent: Int64) {
        let engine = try engine(name)
        engine.writeBacklogBytes = backlog ?? -1          // -1: rclone's option is off
        engine.extraArguments = ["--bwlimit", "4M"]
        engine.start()
        wait("mount") { engine.state == .mounted }
        let lock = NSLock()
        var copying = true, most: Int64 = 0
        let sampler = Thread {
            while lock.withLock({ copying }) {
                if let unsent = engine.uploadStatus()?.unsentBytes { lock.withLock { most = max(most, unsent) } }
                usleep(100_000)
            }
        }
        sampler.start()
        let pieces = (0..<12).map { _ in randomData(8) }    // like Time Machine's 8 MB pieces
        let start = Date()
        for (i, piece) in pieces.enumerated() {
            try piece.write(to: engine.mountPoint.appendingPathComponent("\(name)-\(i).bin"))
        }
        let seconds = Date().timeIntervalSince(start)
        // rclone queues a file for upload up to a second after it is closed: a copy that ends in
        // 0.2 s is all written before most of it shows as waiting (peaks of 42-101 MB were seen
        // when sampling stopped here). At 4 MB/s about 6 MB uploads meanwhile.
        usleep(1_500_000)
        lock.withLock { copying = false }
        // Everything still arrives, whole.
        wait("uploaded", seconds: 120) { engine.uploadStatus()?.unsentBytes == 0 }
        for (i, piece) in pieces.enumerated() {
            let stored = store.appendingPathComponent("\(name)-\(i).bin")
            XCTAssertEqual(try? Data(contentsOf: stored), piece, "\(stored.lastPathComponent) differs in the bucket")
        }
        engine.stop()
        return (seconds, lock.withLock { most })
    }

    /// Writes go at the speed of the upload, as to a network disk (rclone patched with
    /// --vfs-write-backlog, scripts/build-rclone.sh). Without it the copy ends at once and all of
    /// it waits in the cache, which is how a backup filled the Mac's disk (2026-12-09).
    func testWritesWaitForUploadsLikeANetworkDisk() throws {
        let mebibyte: Int64 = 1_048_576
        let held = try copyWhileUploadIsSlow("backlog-on", backlog: 16 * mebibyte)
        let free = try copyWhileUploadIsSlow("backlog-off", backlog: nil)
        print("write backlog on: \(held.seconds) s, at most \(held.mostUnsent) bytes waiting; off: \(free.seconds) s, \(free.mostUnsent) bytes")
        // On: 96 MB with 16 MB allowed to wait takes about (96 - 16) / 4 = 20 s. What waits stays
        // near 16 MB: the file being written is not counted (a file is uploaded whole), and the
        // Mac's NFS client may send a few writes at once, so allow two more 8 MB pieces.
        XCTAssertGreaterThan(held.seconds, 12, "the copy did not wait for the upload")
        XCTAssertLessThanOrEqual(held.mostUnsent, 32 * mebibyte, "more than the backlog waited to upload")
        // Off: the copy runs ahead of the upload.
        XCTAssertLessThan(free.seconds, held.seconds / 2)
        XCTAssertGreaterThan(free.mostUnsent, 48 * mebibyte)
    }

    /// Files still waiting to upload when rclone stops are uploaded after it starts again, and
    /// still read back whole afterwards. Stock rclone threw such a file away the first time it was
    /// opened after that upload ("removed cache file as stale (remote deleted)") and read it as
    /// empty: Time Machine's backup failed its check twice (2026-12-10 08:05, 2026-12-11 09:22).
    /// patches/rclone/02-vfs-reload-object.patch fixes it.
    func testFilesUploadedAfterARestartStillReadBack() throws {
        let drive = self.drive("reload")                  // one drive, so both runs share its cache
        let first = try engine("reload", drive: drive)
        first.writeBackSeconds = 3600                     // they stay waiting
        first.start()
        wait("mount") { first.state == .mounted }
        let pieces = (0..<4).map { _ in randomData(8) }
        for (i, piece) in pieces.enumerated() {
            try piece.write(to: first.mountPoint.appendingPathComponent("reload-\(i).bin"))
        }
        wait("queued") { (first.uploadStatus()?.unsentBytes ?? 0) >= 4 * 8 * 1_048_576 }
        first.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.appendingPathComponent("reload-0.bin").path))

        let second = try engine("reload", drive: drive)
        second.start()
        wait("mount") { second.state == .mounted }
        wait("uploaded", seconds: 120) { second.uploadStatus()?.unsentBytes == 0 }
        var wrong = 0
        for (i, piece) in pieces.enumerated() {
            XCTAssertEqual(try? Data(contentsOf: store.appendingPathComponent("reload-\(i).bin")), piece)
            let read = try? Data(contentsOf: second.mountPoint.appendingPathComponent("reload-\(i).bin"))
            if read != piece { wrong += 1 }
            XCTAssertEqual(read?.count, piece.count, "reload-\(i).bin does not read back through the drive")
            XCTAssertTrue(read == piece, "reload-\(i).bin reads back different")
        }
        let log = (try? String(contentsOf: paths("reload").log(for: drive), encoding: .utf8)) ?? ""
        XCTAssertFalse(log.contains("stale (remote deleted)"), "rclone threw away a file it had just uploaded")
        if wrong > 0 || log.contains("stale (remote deleted)") {
            print(log.split(separator: "\n").filter { $0.contains("reload-") || $0.contains("ERROR") }.suffix(40).joined(separator: "\n"))
        }
        second.stop()
    }

    /// A file in the bucket whose cached copy is empty and has no fingerprint, as rclone's
    /// restart bug left 19 pieces of a backup on 2026-12-11, reads back whole. Stock rclone read
    /// such a file as zeros even after a restart: Time Machine found its backup damaged again.
    /// patches/rclone/03-vfs-unfingerprinted-cache-file.patch fixes it.
    func testAnEmptyLeftoverCacheCopyDoesNotHideTheFile() throws {
        var drive = self.drive("leftover")
        drive.bucket = "leftoverbucket"
        let piece = try Data(contentsOf: Self.work.appendingPathComponent("store/leftoverbucket/leftover.bin"))

        let first = try engine("leftover", drive: drive)
        first.start()
        wait("mount") { first.state == .mounted }
        XCTAssertEqual(try Data(contentsOf: first.mountPoint.appendingPathComponent("leftover.bin")), piece)
        first.stop()

        // What the bug left in the cache: an empty copy, not dirty, with no fingerprint
        let cache = paths("leftover").cache(for: drive)
        let files = FileManager.default.enumerator(at: cache, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.lastPathComponent == "leftover.bin" }
        let data = try XCTUnwrap(files.first { $0.path.contains("/vfs/") })
        let meta = try XCTUnwrap(files.first { $0.path.contains("/vfsMeta/") })
        try Data().write(to: data)
        try Data(#"{"ModTime":"2026-12-11T09:22:36.406-05:00","ATime":"2026-12-11T09:22:51.390003-05:00","Size":0,"Rs":null,"Fingerprint":"","Dirty":false}"#.utf8).write(to: meta)

        let second = try engine("leftover", drive: drive)
        second.start()
        wait("mount") { second.state == .mounted }
        let read = try? Data(contentsOf: second.mountPoint.appendingPathComponent("leftover.bin"))
        XCTAssertEqual(read?.count, piece.count)
        XCTAssertTrue(read == piece, "leftover.bin does not read back as it is in the bucket")
        second.stop()
    }

    /// A cached file stays in the cache however long ago it was last read, until the cache
    /// limit needs the room. rclone's default dropped every file not read for an hour: Time
    /// Machine backs up hourly, found the pieces of its disk gone each time, and on
    /// 2026-12-12 16:09 gave up waiting while ~1 s fetches brought them back ("missing band 0").
    /// The cache limit changes while the drive runs (rclone patch 04, vfs/cache-max-size), and
    /// rclone empties uploaded files at once to fit it: how the app keeps 25 GB free without
    /// emptying the whole cache or remounting under Time Machine.
    func testCacheLimitChangesWhileMounted() throws {
        let drive = self.drive("refit")
        let engine = try engine("refit", drive: drive)
        engine.extraArguments = ["--vfs-cache-poll-interval", "2s"]   // rclone counts its cache at each poll
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        for name in ["a", "b", "c"] {
            try randomData(8).write(to: engine.mountPoint.appendingPathComponent("\(name).bin"))
        }
        wait("uploaded", seconds: 90) {
            engine.uploadStatus()?.unsentBytes == 0
                && ["a", "b", "c"].allSatisfy { FileManager.default.fileExists(atPath: self.store.appendingPathComponent("\($0).bin").path) }
        }
        wait("counted", seconds: 30) { (engine.uploadStatus()?.cacheBytes ?? 0) >= 3 * 8 * 1_048_576 }

        XCTAssertEqual(engine.setCacheLimit(bytes: 10_000_000), 10_000_000)
        let after = try XCTUnwrap(engine.uploadStatus()).cacheBytes
        XCTAssertLessThanOrEqual(after, 10_000_000, "rclone did not empty the cache to the new limit")
        // The files are still the drive's, read back from the bucket.
        XCTAssertEqual(try Data(contentsOf: engine.mountPoint.appendingPathComponent("a.bin")).count, 8 * 1_048_576)

        // refitCache applies the fit for the space free now, in rclone's count.
        let fit = try XCTUnwrap(engine.refitCache())
        XCTAssertEqual(Double(try XCTUnwrap(engine.setCacheLimit(bytes: nil))), Double(fit.rcloneLimitBytes),
                       accuracy: Double(fit.rcloneLimitBytes) * 0.001)
        XCTAssertEqual(engine.cacheFit, fit)
    }

    /// Writes wait while more than half the cache limit is waiting to upload. The cache limit is
    /// fitted again every minute; the write limit was set only at launch. A launch with the disk
    /// nearly full left it at 5 GB for hours after the cache limit rose to 43 GB (2026-12-14):
    /// the upload queue stayed full at 5 GB and a backup copied 3 GB an hour. The write limit
    /// changes while the drive runs (rclone patch 05, vfs/write-backlog) and follows the fit.
    func testWriteLimitFollowsTheCacheLimit() throws {
        let drive = self.drive("backlog")
        let engine = try engine("backlog", drive: drive)
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }

        // At launch: half the cache limit fitted then.
        let atLaunch = try XCTUnwrap(engine.cacheFit)
        // rclone reads a byte count slightly inexactly (see cacheLimitArgument), so not compared exactly.
        func half(of fit: CacheFit) -> Double { Double(DriveEngine.writeBacklog(limitGB: fit.limitGB)) }
        XCTAssertEqual(Double(try XCTUnwrap(engine.setWriteBacklog(bytes: nil))), half(of: atLaunch),
                       accuracy: half(of: atLaunch) * 0.001)

        // As after a launch with little space free: a small write limit. The next fit corrects it.
        XCTAssertEqual(engine.setWriteBacklog(bytes: 1_000_000), 1_000_000)
        let fit = try XCTUnwrap(engine.refitCache())
        XCTAssertEqual(Double(try XCTUnwrap(engine.setWriteBacklog(bytes: nil))), half(of: fit), accuracy: half(of: fit) * 0.001)
        XCTAssertGreaterThan(DriveEngine.writeBacklog(limitGB: fit.limitGB), 1_000_000)

        // A limit given by hand (tests of the wait itself) is left alone.
        engine.writeBacklogBytes = 2_000_000
        XCTAssertEqual(engine.setWriteBacklog(bytes: 2_000_000), 2_000_000)
        XCTAssertNotNil(engine.refitCache())
        XCTAssertEqual(engine.setWriteBacklog(bytes: nil), 2_000_000)
    }

    /// Time Machine's disk changes a few blocks of a piece at a time. For a piece that is in the
    /// bucket but not in the cache, stock rclone downloads the rest of the piece before the write's
    /// close returns; from Hugging Face that is 5-10 s a piece, one after another, and a flush
    /// that reached a couple of dozen such pieces passed the 120 s macOS gives it: the backup
    /// disk gave up and the backup failed (2026-12-14 19:06, 22:01, 22:42). With rclone patch 06
    /// the close returns at once and the uploader fetches the rest before it uploads.
    func testChangingPartOfAFileNotInTheCacheDoesNotWaitForTheRest() throws {
        let drive = self.drive("part")
        // A piece uploaded earlier and no longer in the cache: it is only in the bucket.
        let piece = randomData(8)
        let first = try engine("part", drive: drive)
        first.start()
        wait("mount") { first.state == .mounted }
        try piece.write(to: first.mountPoint.appendingPathComponent("part.bin"))
        wait("uploaded", seconds: 90) {
            first.uploadStatus()?.unsentBytes == 0
                && (try? Data(contentsOf: self.store.appendingPathComponent("part.bin"))) == piece
        }
        first.stop()
        try FileManager.default.removeItem(at: paths("part").cache(for: drive))

        let engine = try engine("part", drive: drive)
        engine.writeBackSeconds = 10       // time to read rclone's record before the uploader starts
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        let file = engine.mountPoint.appendingPathComponent("part.bin")
        wait("listed") { FileManager.default.fileExists(atPath: file.path) }

        // Change 4 KiB in the middle, as the disk image does, and flush it.
        let change = randomData(1).prefix(4096)
        let offset = UInt64(3 * 1_048_576)
        let handle = try FileHandle(forUpdating: file)
        try handle.seek(toOffset: offset)
        try handle.write(contentsOf: change)
        try handle.synchronize()
        try handle.close()

        // rclone's record of the cache file, right after the close: not all of the piece is there.
        // (Stock rclone has the whole 8 MiB by now. More than the 4 KiB written may be there:
        // 5 MiB was, on 2026-12-14, read ahead for the Mac's own read of the file.)
        let cache = paths("part").cache(for: drive)
        var present: Int64?
        wait("record", seconds: 10) {
            let records = (FileManager.default.enumerator(at: cache, includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL } ?? []).filter { $0.lastPathComponent == "part.bin" && $0.path.contains("/vfsMeta/") }
            guard let meta = records.first, let data = try? Data(contentsOf: meta),
                  let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let ranges = record["Rs"] as? [[String: Any]], !ranges.isEmpty else { return false }
            present = ranges.reduce(Int64(0)) { $0 + (($1["Size"] as? NSNumber)?.int64Value ?? 0) }
            return true
        }
        XCTAssertLessThan(try XCTUnwrap(present), Int64(piece.count),
                          "the close waited for rclone to download the rest of the file")

        // The uploader fetches the rest and uploads: the bucket has the old piece with the change in it.
        var expected = piece
        expected.replaceSubrange(Int(offset)..<Int(offset) + change.count, with: change)
        wait("uploaded", seconds: 90) {
            engine.uploadStatus()?.unsentBytes == 0
                && (try? Data(contentsOf: self.store.appendingPathComponent("part.bin"))) == expected
        }
        XCTAssertEqual(try Data(contentsOf: store.appendingPathComponent("part.bin")), expected,
                       "the bucket does not hold the old piece with the change in it")
        XCTAssertEqual(try Data(contentsOf: file), expected)
    }

    func testCachedFilesStayUntilTheCacheNeedsTheRoom() throws {
        let drive = self.drive("keep")
        let piece = randomData(8)

        // Written through the drive, as Time Machine writes its pieces, and uploaded.
        let first = try engine("keep", drive: drive)
        first.start()
        wait("mount") { first.state == .mounted }
        try piece.write(to: first.mountPoint.appendingPathComponent("keep.bin"))
        wait("uploaded", seconds: 90) {
            first.uploadStatus()?.unsentBytes == 0
                && FileManager.default.fileExists(atPath: self.store.appendingPathComponent("keep.bin").path)
        }
        XCTAssertEqual(try Data(contentsOf: first.mountPoint.appendingPathComponent("keep.bin")), piece)
        first.stop()

        // Two hours pass before the next backup reads it: rclone keeps the last read in the record.
        let cache = paths("keep").cache(for: drive)
        let files = FileManager.default.enumerator(at: cache, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.lastPathComponent == "keep.bin" }
        let data = try XCTUnwrap(files.first { $0.path.contains("/vfs/") })
        let meta = try XCTUnwrap(files.first { $0.path.contains("/vfsMeta/") })
        var record = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: meta)) as? [String: Any])
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        record["ATime"] = format.string(from: Date().addingTimeInterval(-7200))
        try JSONSerialization.data(withJSONObject: record).write(to: meta)

        let second = try engine("keep", drive: drive)
        second.extraArguments = ["--vfs-cache-poll-interval", "2s"]   // the cleaner runs every minute
        let log = paths("keep").log(for: drive)
        let before = DriveEngine.size(of: log)
        second.start()
        wait("mount") { second.state == .mounted }
        // Two passes of the cleaner after the mount.
        wait("cleaner") {
            let handle = try? FileHandle(forReadingFrom: log)
            try? handle?.seek(toOffset: before)
            let text = String(decoding: handle?.readDataToEndOfFile() ?? Data(), as: UTF8.self)
            return text.components(separatedBy: "vfs cache: cleaned:").count > 2
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: data.path),
                      "rclone dropped keep.bin from the cache, with the cache far from full")
        second.stop()
    }

    func testUnsentBytesAreCountedUntilUploaded() throws {
        let engine = try engine("unsent")
        engine.writeBackSeconds = 25
        engine.start()
        wait("mount") { engine.state == .mounted }
        for i in 0..<3 {
            try randomData(8).write(to: engine.mountPoint.appendingPathComponent("unsent-\(i).bin"))
        }
        // The three files, plus a 4 KB "._" file macOS writes beside each over NFS.
        let written: Int64 = 3 * 8 * 1_048_576
        wait("queued") { (written...written + 65_536).contains(engine.uploadStatus()?.unsentBytes ?? 0) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.appendingPathComponent("unsent-0.bin").path))
        wait("uploaded", seconds: 90) { engine.uploadStatus()?.unsentBytes == 0 }
        for i in 0..<3 {
            XCTAssertTrue(FileManager.default.fileExists(atPath: store.appendingPathComponent("unsent-\(i).bin").path))
        }
        engine.stop()
    }

    func testKilledMountComesBackAndFinishesUploads() throws {
        let engine = try engine("crash")
        engine.writeBackSeconds = 4
        engine.start()
        wait("mount") { engine.state == .mounted }
        let data = randomData(24)
        let file = engine.mountPoint.appendingPathComponent("crash.bin")
        try data.write(to: file)
        // Kill rclone before the upload has started.
        let found = Shell.run("/usr/bin/pgrep", ["-f", "nfsmount HD:testbucket \(engine.mountPoint.path)"])
        let pid = Int32(found.output.split(separator: "\n").first.map(String.init) ?? "") ?? 0
        XCTAssertGreaterThan(pid, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.appendingPathComponent("crash.bin").path))
        kill(pid, SIGKILL)
        wait("engine notices") { engine.state != .mounted }
        wait("remount", seconds: 90) { engine.state == .mounted && engine.isMounted }
        wait("upload after restart", seconds: 90) {
            FileManager.default.fileExists(atPath: self.store.appendingPathComponent("crash.bin").path)
        }
        XCTAssertEqual(sha(store.appendingPathComponent("crash.bin")),
                       SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
        engine.stop()
    }

    /// Seconds for `rounds` in-place 8 MB rewrites (each followed by fsync) of one file,
    /// the way a disk image writes its bands.
    func rewriteSeconds(_ file: URL, rounds: Int = 4) throws -> TimeInterval {
        let block = randomData(8)
        if !FileManager.default.fileExists(atPath: file.path) { try block.write(to: file) }
        let fd = open(file.path, O_RDWR)
        XCTAssertGreaterThanOrEqual(fd, 0)
        defer { close(fd) }
        let started = Date()
        for _ in 0..<rounds {
            let written = block.withUnsafeBytes { pwrite(fd, $0.baseAddress, block.count, 0) }
            XCTAssertEqual(written, block.count)
            XCTAssertEqual(fsync(fd), 0)
        }
        return Date().timeIntervalSince(started)
    }

    func testBandWritesStayFastInAFolderOfManyBands() throws {
        // A Time Machine disk of 1.5 TB has ~65,000 bands (seen 2026-12-09). With rclone's
        // default in-memory NFS handle cache each write cost time in proportion to the number
        // of handles rclone had given out (one per band touched): writes slowed to ~3 MB/s,
        // Time Machine's flushes over SMB timed out and the backup failed. Listing the folder
        // hands out a handle for every file, as a long backup does; writes must then cost
        // about what they cost before.
        var bands = drive("manybands")
        bands.bucket = "bandbucket"
        let engine = try engine("manybands", drive: bands)
        engine.start()
        defer { engine.stop() }
        wait("mount") { engine.state == .mounted }
        let few = engine.mountPoint.appendingPathComponent("fewbands")
        try FileManager.default.createDirectory(at: few, withIntermediateDirectories: true)
        let small = try rewriteSeconds(few.appendingPathComponent("10"))
        let listed = try FileManager.default.contentsOfDirectory(atPath: engine.mountPoint.appendingPathComponent("manybands").path)
        XCTAssertEqual(listed.count, Self.manyBands)
        let after = try rewriteSeconds(few.appendingPathComponent("10"))
        let big = try rewriteSeconds(engine.mountPoint.appendingPathComponent("manybands/10"))
        print("band rewrites: before \(small)s, after 25,000 handles \(after)s, in the big folder \(big)s")
        XCTAssertLessThan(after, max(small * 2, 0.5), "writes slow down with the number of handles given out")
        XCTAssertLessThan(big, max(small * 2, 0.5), "writes slow down with the number of files in the folder")
    }

    func testMountMovesDataInLargeRequests() throws {
        // rclone's NFS server opens the file and saves its cache record for every request.
        // At macOS's default 32 KB that is ~32,000 of each per GB, and the backup disk's
        // writes could not keep up with Time Machine (2026-12-09). The kernel must report
        // 1 MB requests for the mount.
        let engine = try engine("bigrequests")
        engine.start()
        defer { engine.stop() }
        wait("mount") { engine.state == .mounted }
        let stats = Shell.run("/usr/bin/nfsstat", ["-m", engine.mountPoint.path]).output
        XCTAssertTrue(stats.contains("rsize=1048576"), stats)
        XCTAssertTrue(stats.contains("wsize=1048576"), stats)
        let data = randomData(64)
        let file = engine.mountPoint.appendingPathComponent("big-requests.bin")
        try data.write(to: file)
        wait("upload") { FileManager.default.fileExists(atPath: self.store.appendingPathComponent("big-requests.bin").path) }
        wait("whole file uploaded") { self.sha(self.store.appendingPathComponent("big-requests.bin")) ==
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    }

    func testMountLeftByAForceQuitAppIsReplaced() throws {
        // First engine mounts; then it is abandoned without stop(), as when the app is force-quit.
        let first = try engine("orphan")
        first.start()
        wait("mount") { first.state == .mounted }
        let mountPoint = first.mountPoint.path
        let orphans = DriveEngine.mountProcesses(remote: "testbucket", mountPoint: mountPoint)
        XCTAssertEqual(orphans.count, 1)
        first.abandonForTesting()

        let second = try engine("orphan")
        second.start()
        wait("second mount") { second.state == .mounted }
        let now = DriveEngine.mountProcesses(remote: "testbucket", mountPoint: mountPoint)
        XCTAssertEqual(now.count, 1)
        XCTAssertNotEqual(now, orphans)                    // the old rclone is gone, a new one serves
        try Data("after".utf8).write(to: second.mountPoint.appendingPathComponent("orphan.txt"))
        wait("upload") { FileManager.default.fileExists(atPath: self.store.appendingPathComponent("orphan.txt").path) }
        second.stop()
        XCTAssertEqual(DriveEngine.mountProcesses(remote: "testbucket", mountPoint: mountPoint).count, 0)
    }

    // MARK: - Backup disk image

    func testEncryptedBackupDiskSurvivesAColdRemount() throws {
        var drive = self.drive("image")
        drive.backup = BackupImage(imageName: "Test.sparsebundle",
                                   volumeName: "HDTest-\(UUID().uuidString.prefix(6))", sizeGB: 1)
        let paths = self.paths("image")
        let password = Keychain.generateRecoveryKey()
        var engine = try engine("image", drive: drive)
        engine.start()
        wait("mount") { engine.state == .mounted }
        let image = paths.imageURL(for: drive)!
        try DiskImage.create(at: image, sizeGB: 1, volumeName: drive.backup!.volumeName, password: password)
        let volume = try DiskImage.attach(image, password: password)
        XCTAssertEqual(DiskImage.attachedVolume(of: image)?.path, volume.path)
        let data = randomData(40)
        try data.write(to: volume.appendingPathComponent("payload.bin"))
        try DiskImage.detach(volume)
        XCTAssertNil(DiskImage.attachedVolume(of: image))
        wait("uploads", seconds: 120) { engine.uploadStatus()?.pending == 0 }
        engine.stop()

        // Nothing in the bucket is readable without the password.
        let bands = store.appendingPathComponent("Test.sparsebundle/bands")
        XCTAssertGreaterThan(try FileManager.default.contentsOfDirectory(atPath: bands.path).count, 3)
        XCTAssertThrowsError(try DiskImage.attach(image, password: "wrong password"))

        // Empty the local cache, remount: the image must come back from the bucket alone.
        try FileManager.default.removeItem(at: paths.cache(for: drive))
        engine = try self.engine("image", drive: drive)
        engine.start()
        wait("remount") { engine.state == .mounted }
        let again = try DiskImage.attach(image, password: password, readOnly: true)
        XCTAssertEqual(try Data(contentsOf: again.appendingPathComponent("payload.bin")), data)
        try DiskImage.detach(again)
        engine.stop()
    }

    func testTimeMachineCommandQuotesTheVolume() {
        XCTAssertEqual(TimeMachine.addDestinationCommand(volume: URL(fileURLWithPath: "/Volumes/Sam's Backup")),
                       "/usr/bin/tmutil setdestination -a '/Volumes/Sam'\\''s Backup'")
    }

    /// The chain Time Machine backs up through: bucket mount -> disk image -> local share.
    /// Time Machine's own write test deletes a file while it is open and keeps writing; the
    /// bucket mount alone cannot do that (or a rename), so this checks both through the share.
    func testBackupShareOnTheBackupDiskTakesOpenFileRenamesAndDeletes() throws {
        try XCTSkipUnless(ShareServer.isInstalled, "Samba is not installed (brew install samba)")
        var drive = self.drive("share")
        drive.backup = BackupImage(imageName: "Share.sparsebundle",
                                   volumeName: "HDShare-\(UUID().uuidString.prefix(6))", sizeGB: 1)
        let paths = self.paths("share")
        let key = Keychain.generateRecoveryKey()
        let engine = try engine("share", drive: drive)
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        let image = paths.imageURL(for: drive)!
        try DiskImage.create(at: image, sizeGB: 1, volumeName: drive.backup!.volumeName, password: key)
        let volume = try DiskImage.attach(image, password: key, hidden: true)
        defer { try? DiskImage.detach(volume, force: true) }

        let port = ShareServer.freePort(from: 14455)
        let password = ShareServer.generatePassword()
        let server = try ShareServer(folder: volume.appendingPathComponent("TimeMachine"),
                                     port: port, password: password)
        try server.start()
        defer { server.stop() }
        XCTAssertTrue(server.isRunning)
        XCTAssertTrue(ShareServer.accepts(port: port))
        // A second server must not take over, or share, a port that is already answered.
        let squatter = try ShareServer(folder: volume.appendingPathComponent("Other"), port: port, password: password,
                                       directory: FileManager.default.temporaryDirectory.appendingPathComponent("hd\(port)b"))
        XCTAssertThrowsError(try squatter.start())
        XCTAssertTrue(server.isRunning)

        // Connect the way macOS does, with the login.
        let mount = Self.work.appendingPathComponent("share-mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let connected = Shell.run("/sbin/mount_smbfs",
                                  ["//\(server.account):\(password)@127.0.0.1:\(port)/\(server.share)", mount.path])
        XCTAssertTrue(connected.succeeded, connected.error)
        defer { Shell.run("/sbin/umount", ["-f", mount.path]) }
        XCTAssertEqual(server.account, "hd\(port)")
        let refused = Shell.run("/sbin/mount_smbfs",
                                ["//\(server.account):wrong@127.0.0.1:\(port)/\(server.share)", mount.path + "-no"])
        XCTAssertFalse(refused.succeeded)

        // Delete while open, keep writing, flush to disk, read back.
        let doomed = mount.appendingPathComponent(".iotest").path
        var descriptor = open(doomed, O_RDWR | O_CREAT | O_EXCL, 0o600)
        XCTAssertGreaterThanOrEqual(descriptor, 0)
        XCTAssertEqual(unlink(doomed), 0)
        let block = [UInt8](repeating: 7, count: 1 << 20)
        XCTAssertEqual(write(descriptor, block, block.count), block.count)
        XCTAssertEqual(fcntl(descriptor, F_FULLFSYNC), 0, String(cString: strerror(errno)))
        var back = [UInt8](repeating: 0, count: 16)
        XCTAssertEqual(pread(descriptor, &back, 16, 0), 16)
        XCTAssertEqual(back, [UInt8](repeating: 7, count: 16))
        XCTAssertEqual(close(descriptor), 0)

        // Rename while open: what is written afterwards must be in the renamed file.
        let before = mount.appendingPathComponent("a.bin"), after = mount.appendingPathComponent("b.bin")
        descriptor = open(before.path, O_RDWR | O_CREAT | O_EXCL, 0o600)
        XCTAssertEqual(rename(before.path, after.path), 0)
        let data = randomData(24)
        let written = data.withUnsafeBytes { write(descriptor, $0.baseAddress, data.count) }
        XCTAssertEqual(written, data.count)
        XCTAssertEqual(fsync(descriptor), 0, String(cString: strerror(errno)))
        XCTAssertEqual(close(descriptor), 0)
        XCTAssertEqual(try Data(contentsOf: after), data)

        // Time Machine keeps its backups as a disk image of its own on the share. Make one the
        // same way, and find and open it again from the backup disk, as a restore does.
        let inner = mount.appendingPathComponent("somemac.sparsebundle")
        let made = Shell.run("/usr/bin/hdiutil", ["create", "-size", "200m", "-type", "SPARSEBUNDLE", "-fs", "Case-sensitive APFS",
                                                    "-volname", "HDInner-\(UUID().uuidString.prefix(6))", inner.path])
        XCTAssertTrue(made.succeeded, made.error)
        let innerVolume = try DiskImage.attach(inner, password: "")
        try data.write(to: innerVolume.appendingPathComponent("restored.bin"))
        try DiskImage.detach(innerVolume)
        let found = try DiskImage.backupBundles(in: volume.appendingPathComponent("TimeMachine"))
        XCTAssertEqual(found.map(\.lastPathComponent), ["somemac.sparsebundle"])
        let reopened = try DiskImage.attach(found[0], password: "", readOnly: true)
        XCTAssertEqual(try Data(contentsOf: reopened.appendingPathComponent("restored.bin")), data)
        try DiskImage.detach(reopened)

        // The data lands on the backup disk, whose pieces go to the bucket.
        XCTAssertEqual(try Data(contentsOf: volume.appendingPathComponent("TimeMachine/b.bin")), data)
        Shell.run("/sbin/umount", ["-f", mount.path])
        server.stop()
        XCTAssertFalse(ShareServer.accepts(port: port))
        try DiskImage.detach(volume)
        let bands = Self.work.appendingPathComponent("store/testbucket/Share.sparsebundle/bands")
        wait("pieces reach the bucket", seconds: 90) {
            ((try? FileManager.default.contentsOfDirectory(atPath: bands.path))?.count ?? 0) >= 3
        }
    }

    /// No limit until half of what may wait is waiting; then slower and slower, but never nothing.
    func testBrakeSlowsTheShareAsTheQueueFills() {
        func rate(_ part: Double) -> Double? { WriteBrake.bytesPerSecond(waiting: Int64(part * 25e9), limit: 25_000_000_000) }
        XCTAssertNil(rate(0)); XCTAssertNil(rate(0.5))
        XCTAssertNil(WriteBrake.bytesPerSecond(waiting: 1, limit: 0))
        let rates = stride(from: 0.51, through: 0.8, by: 0.01).map { rate($0)! }
        XCTAssertEqual(rates, rates.sorted(by: >))
        XCTAssertGreaterThan(rates.first!, 50_000_000)
        XCTAssertEqual(rate(0.65)!, (WriteBrake.fastest * WriteBrake.slowest).squareRoot(), accuracy: 1000)
        XCTAssertEqual(rate(0.8)!, WriteBrake.slowest, accuracy: 1); XCTAssertEqual(rate(3)!, WriteBrake.slowest, accuracy: 1)
    }

    /// Samba takes a request only if its number is below what it has granted so far, counted from the
    /// oldest number it has not received. The relay held 8 writes of 1 MB, all 128 credits, and let the
    /// Mac's next request overtake them: "bad message_id 331254 (granted = 127, low = 331126, range =
    /// 128)", and Samba closed the connection (2026-12-27 23:20:40). The same numbers, sent to a real
    /// Samba through the relay: every request must be answered.
    @available(macOS, deprecated: 10.15)
    func testARequestPastTheCreditsWaitsForTheHeldWrites() throws {
        let result = try heldWrites("overtake", port: 14695) { _ in }
        XCTAssertFalse(result.log.contains("bad message_id"), "Samba refused a request and closed the connection")
        XCTAssertEqual(result.unanswered, [], "requests never answered")
    }

    /// macOS gives Time Machine 60 s to stop. The brake held its last writes, it had not finished by
    /// then ("Backupd exiting because cancellation took too long", 2026-12-28 06:35:21), and it left
    /// its disk and the share open. Once a backup stops, held writes must go through at once.
    @available(macOS, deprecated: 10.15)
    func testHeldWritesGoThroughAtOnceWhenABackupStops() throws {
        let result = try heldWrites("stopping", port: 14715) { server in
            server.letPass(forGood: true)
            XCTAssertNil(server.hold(unsentBytes: 1_000_000, limitBytes: 1_000_000), "a late status must not slow it again")
        }
        XCTAssertEqual(result.unanswered, [])
        XCTAssertLessThan(result.seconds, 3, "8 MB at the slowest speed takes 20 s")
    }

    /// Sign in to a real share like the Mac does, have the relay hold 8 writes of 1 MB, ask one thing
    /// more, call `then`, and wait for the answers.
    @available(macOS, deprecated: 10.15)      // MD4 is what the sign-in is made of
    func heldWrites(_ name: String, port first: Int, then: (ShareServer) -> Void) throws
        -> (unanswered: Set<UInt64>, seconds: Double, log: String) {
        try XCTSkipUnless(ShareServer.isInstalled, "Samba is not installed (brew install samba)")
        let port = ShareServer.freePort(from: first)
        let logs = Self.work.appendingPathComponent("\(name)-logs")
        let password = ShareServer.generatePassword()
        let server = try ShareServer(folder: Self.work.appendingPathComponent("\(name)-folder"), port: port,
                                     password: password, logs: logs)
        try server.start()
        defer { server.stop() }

        func sambaLog() -> String {
            (try? FileManager.default.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil))?
                .filter { $0.lastPathComponent.hasPrefix("log") }
                .compactMap { try? String(contentsOf: $0, encoding: .isoLatin1) }.joined() ?? ""
        }

        let mac = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(mac) }
        var patience = timeval(tv_sec: 45, tv_usec: 0)              // as long as the Mac waits
        setsockopt(mac, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        var quiet: Int32 = 1
        setsockopt(mac, SOL_SOCKET, SO_NOSIGPIPE, &quiet, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = in_port_t(port).bigEndian
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(mac, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(connected, 0)

        func little(_ value: UInt64, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * UInt64($0))) } }
        var session: UInt64 = 0
        func send(command: UInt64, number: UInt64, charge: UInt64 = 1, body: [UInt8]) -> Bool {
            let header: [UInt8] = [0xFE, 0x53, 0x4D, 0x42] + little(64, 2) + little(charge, 2) + little(0, 4)
                + little(command, 2) + little(128, 2) + little(0, 8) + little(number, 8) + little(0, 8) + little(session, 8) + little(0, 16)
            let length = header.count + body.count
            let message = [0, UInt8(length >> 16), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF)] + header + body
            var at = 0
            while at < message.count {
                let n = message[at...].withUnsafeBytes { Darwin.send(mac, $0.baseAddress, $0.count, 0) }
                guard n > 0 else { return false }
                at += n
            }
            return true
        }
        func receive(_ count: Int) -> [UInt8]? {
            var bytes = [UInt8](repeating: 0, count: count), at = 0
            while at < count {
                let n = bytes.withUnsafeMutableBytes { recv(mac, $0.baseAddress! + at, count - at, 0) }
                guard n > 0 else { return nil }
                at += n
            }
            return bytes
        }
        func value(_ bytes: [UInt8], _ range: Range<Int>) -> UInt64 { bytes[range].reversed().reduce(0) { $0 << 8 | UInt64($1) } }
        /// One answer: the number it answers, the credits it grants, and all of it.
        func answer() -> (number: UInt64, credits: UInt64, all: [UInt8])? {
            guard let size = receive(4), let message = receive(Int(size[1]) << 16 | Int(size[2]) << 8 | Int(size[3])),
                  message.count >= 64 else { return nil }
            return (value(message, 24..<32), value(message, 14..<16), message)
        }
        let echo = little(4, 2) + little(0, 2)
        var next: UInt64 = 0, granted: UInt64 = 1
        let negotiate = little(36, 2) + little(1, 2) + little(1, 2) + little(0, 2) + little(0x40, 4)
            + [UInt8](repeating: 7, count: 16) + little(104, 4) + little(1, 2) + little(0, 2) + little(0x0311, 2)
            + little(0, 2) + little(1, 2) + little(38, 2) + little(0, 4)            // from byte 104: how to hash the sign-in
            + little(1, 2) + little(32, 2) + little(1, 2) + [UInt8](repeating: 5, count: 32)
        XCTAssertTrue(send(command: 0, number: next, charge: 0, body: negotiate)); next += 1
        let agreed = try XCTUnwrap(answer(), "no answer to the negotiation: \(sambaLog())")
        XCTAssertEqual(value(agreed.all, 8..<12), 0, "Samba refused the negotiation")
        granted += agreed.credits

        // Sign in (NTLMv2): before that, Samba closes the connection on any other request.
        func signIn(_ token: [UInt8]) throws -> [UInt8] {
            let body = little(25, 2) + [0, 1] + little(0, 8) + little(88, 2) + little(UInt64(token.count), 2) + little(0, 8) + token
            XCTAssertTrue(send(command: 1, number: next, body: body)); next += 1
            let reply = try XCTUnwrap(answer(), "no answer to the sign-in: \(sambaLog())")
            granted += reply.credits
            session = value(reply.all, 40..<48)
            return reply.all
        }
        func keyed(_ key: [UInt8], _ bytes: [UInt8]) -> [UInt8] {
            Array(HMAC<Insecure.MD5>.authenticationCode(for: bytes, using: SymmetricKey(data: key)))
        }
        func wide(_ text: String) -> [UInt8] { text.utf16.flatMap { little(UInt64($0), 2) } }
        let mark = Array("NTLMSSP\0".utf8), flags = little(0x2008_8205, 4)
        let first = try signIn(mark + little(1, 4) + flags + little(0, 16))
        let at = Int(value(first, 68..<70))
        XCTAssertEqual(Array(first[at..<(at + 8)]), mark)
        let challenge = Array(first[(at + 24)..<(at + 32)])
        let about = at + Int(value(first, (at + 44)..<(at + 48)))
        let target = Array(first[about..<(about + Int(value(first, (at + 40)..<(at + 42))))])
        var hash = [UInt8](repeating: 0, count: 16)
        let secret = wide(password)
        CC_MD4(secret, CC_LONG(secret.count), &hash)
        let key = keyed(hash, wide(server.account.uppercased()))
        let now = UInt64((Date().timeIntervalSince1970 + 11_644_473_600) * 1e7)
        let blob = [1, 1] + little(0, 6) + little(now, 8) + [UInt8](repeating: 9, count: 8) + little(0, 4) + target + little(0, 4)
        let proof = keyed(key, challenge + blob) + blob
        var fields: [UInt8] = [], payload: [UInt8] = []
        for part in [[UInt8](repeating: 0, count: 24), proof, [], wide(server.account), [], []] {
            fields += little(UInt64(part.count), 2) + little(UInt64(part.count), 2) + little(UInt64(64 + payload.count), 4)
            payload += part
        }
        let second = try signIn(mark + little(3, 4) + fields + flags + payload)
        XCTAssertEqual(value(second, 8..<12), 0, "sign-in refused: \(sambaLog())")

        for _ in 0..<200 where granted - next < UInt64(ShareServer.maxCredits) {
            XCTAssertTrue(send(command: 13, number: next, body: echo)); next += 1
            granted += try XCTUnwrap(answer(), "no answer to an echo: \(sambaLog())").credits
        }
        XCTAssertEqual(granted - next, UInt64(ShareServer.maxCredits), "Samba grants what the app sets")

        // Slowest speed: one write takes the relay's allowance, so the 8 after it are all held.
        XCTAssertEqual(server.hold(unsentBytes: 1_000_000, limitBytes: 1_000_000), WriteBrake.slowest)
        let data = [UInt8](repeating: 1, count: ShareServer.maxWriteBytes)
        let write = little(49, 2) + little(112, 2) + little(UInt64(data.count), 4) + little(0, 40) + data
        XCTAssertTrue(send(command: 9, number: next, charge: 16, body: write)); next += 16
        granted += try XCTUnwrap(answer(), "no answer to a write: \(sambaLog())").credits
        XCTAssertEqual(granted - next, UInt64(ShareServer.maxCredits))
        var asked: Set<UInt64> = []
        for _ in 0..<8 {
            XCTAssertTrue(send(command: 9, number: next, charge: 16, body: write))
            asked.insert(next); next += 16
        }
        XCTAssertEqual(next, granted, "all credits are used")
        XCTAssertTrue(send(command: 13, number: next, body: echo))
        asked.insert(next)
        let began = Date()
        then(server)
        while !asked.isEmpty, let one = answer() { asked.remove(one.number) }
        let seconds = Date().timeIntervalSince(began)
        print("held writes, \(name): \(asked.count) unanswered after \(seconds) s")
        return (asked, seconds, sambaLog())
    }

    /// When Time Machine is told that its data is on the disk, it must be: a power cut comes without
    /// warning. Samba answers after `fsync`, which macOS does not carry through to the disk, and the
    /// flush never got to rclone. The whole chain: after each flush through the share, rclone's NFS
    /// server must have been asked to store what was written, before the flush was answered.
    func testAFlushThroughTheShareReachesTheMacsDisk() throws {
        try XCTSkipUnless(ShareServer.isInstalled, "Samba is not installed (brew install samba)")
        var drive = self.drive("realflush")
        drive.backup = BackupImage(imageName: "Flush.sparsebundle",
                                   volumeName: "HDFlush-\(UUID().uuidString.prefix(6))", sizeGB: 2)
        let paths = self.paths("realflush"), image = paths.imageURL(for: drive)!
        let key = Keychain.generateRecoveryKey()
        let engine = try engine("realflush", drive: drive)
        engine.extraArguments = ["--log-level", "DEBUG"]            // each request to store a file is logged
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        try DiskImage.create(at: image, sizeGB: 2, volumeName: drive.backup!.volumeName, password: key)
        let volume = try DiskImage.attach(image, password: key, hidden: true)
        defer { try? DiskImage.detach(volume, force: true) }
        let port = ShareServer.freePort(from: 14735), password = ShareServer.generatePassword()
        let server = try ShareServer(folder: volume.appendingPathComponent("TimeMachine"), port: port,
                                     password: password, logs: Self.work.appendingPathComponent("realflush-logs"))
        try server.start()
        defer { server.stop() }
        let mount = Self.work.appendingPathComponent("realflush-mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let connected = Shell.run("/sbin/mount_smbfs", ["-o", "nobrowse",
            "//\(server.account):\(password)@127.0.0.1:\(port)/\(server.share)", mount.path])
        XCTAssertTrue(connected.succeeded, connected.error)
        defer { Shell.run("/sbin/umount", ["-f", mount.path]) }

        /// Pieces of the backup disk written since they were last stored, by rclone's log.
        func notStored() throws -> [String: Int] {
            var waiting: [String: Int] = [:], asked: [String: Int] = [:]
            for line in try String(contentsOf: paths.log(for: drive), encoding: .utf8).components(separatedBy: "\n") {
                guard let at = line.range(of: "/bands/") else { continue }
                let band = String(line[at.upperBound...].prefix { $0.isHexDigit })
                if line.contains(": >_writeAt: ") { waiting[band, default: 0] += 1 }
                if line.contains(": Commit: ") { asked[band] = waiting[band] ?? 0 }
                if line.contains(": >Commit: err=<nil>"), let covered = asked[band] {
                    waiting[band] = max(0, (waiting[band] ?? 0) - covered); asked[band] = nil
                }
            }
            return waiting.filter { $0.value > 0 }
        }
        var slowest = 0.0
        for number in 0..<8 {
            let file = open(mount.appendingPathComponent("file-\(number)").path, O_RDWR | O_CREAT, 0o600)
            XCTAssertGreaterThanOrEqual(file, 0)
            defer { close(file) }
            let piece = self.randomData(1)
            XCTAssertEqual(piece.withUnsafeBytes { write(file, $0.baseAddress, piece.count) }, piece.count)
            let began = Date()
            XCTAssertEqual(fcntl(file, F_FULLFSYNC), 0)
            slowest = max(slowest, Date().timeIntervalSince(began))
            XCTAssertEqual(try notStored(), [:], "flush \(number) was answered with these writes not stored")
        }
        print("flush through the share: slowest \(slowest) s")
        XCTAssertLessThan(slowest, 5)
    }

    /// macOS gives up on a request that a share has not answered after 120 s of being awake, and on a
    /// share that says nothing for 45 s. While the Mac slept, with the network gone, five reads of the
    /// backup disk ended that way ("READ failed with an error of 60"), and macOS mounted the disk in an
    /// older state and wrote on (2026-12-28 09:29 to 2026-12-29 00:02). A read must take as long as it
    /// takes: here rclone stands still for 150 s.
    func testAReadThroughTheShareWaitsForMinutes() throws {
        try XCTSkipUnless(ShareServer.isInstalled, "Samba is not installed (brew install samba)")
        var drive = self.drive("patience")
        drive.bucket = "leftoverbucket"
        let want = try Data(contentsOf: Self.work.appendingPathComponent("store/leftoverbucket/leftover.bin"))
        let engine = try engine("patience", drive: drive)
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        let port = ShareServer.freePort(from: 14755), password = ShareServer.generatePassword()
        let server = try ShareServer(folder: engine.mountPoint, port: port, password: password,
                                     logs: Self.work.appendingPathComponent("patience-logs"))
        try server.start()
        defer { server.stop() }
        let mount = Self.work.appendingPathComponent("patience-mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let connected = Shell.run("/sbin/mount_smbfs", ["-o", "nobrowse",
            "//\(server.account):\(password)@127.0.0.1:\(port)/\(server.share)", mount.path])
        XCTAssertTrue(connected.succeeded, connected.error)
        defer { Shell.run("/sbin/umount", ["-f", mount.path]) }

        let file = open(mount.appendingPathComponent("leftover.bin").path, O_RDONLY)
        XCTAssertGreaterThanOrEqual(file, 0)
        defer { close(file) }
        _ = fcntl(file, F_NOCACHE, 1)
        let rclone = try XCTUnwrap(Shell.run("/bin/ps", ["-Axo", "pid=,command="]).output.split(separator: "\n")
            .first { $0.contains("nfsmount") && $0.contains(engine.mountPoint.path) }
            .flatMap { Int32($0.split(separator: " ")[0]) })
        XCTAssertEqual(kill(rclone, SIGSTOP), 0)
        let wakes = DispatchTime.now() + 150
        DispatchQueue.global().asyncAfter(deadline: wakes) { kill(rclone, SIGCONT) }
        defer { kill(rclone, SIGCONT) }

        let began = Date()
        var got = Data(), failure: String?
        var piece = [UInt8](repeating: 0, count: 1_048_576)
        while got.count < want.count {
            let count = pread(file, &piece, piece.count, off_t(got.count))
            guard count > 0 else { failure = count < 0 ? String(cString: strerror(errno)) : "end of file"; break }
            got.append(contentsOf: piece[0..<count])
        }
        let seconds = Date().timeIntervalSince(began)
        print("a read while rclone stands still: \(seconds) s, \(failure ?? "no error")")
        XCTAssertNil(failure, "the read failed after \(seconds) s")
        XCTAssertTrue(got == want, "the file does not read back as it is in the bucket")
        XCTAssertGreaterThan(seconds, 125, "the read did not wait, so this proves nothing")
    }

    /// Opening a file, or asking about one, is several requests in one message, and Samba answers
    /// nothing else while its own open waits. With the network slow one such open took 73 s, the Mac
    /// heard nothing for 45 s, dropped the share, and the first full backup was lost in its last step
    /// (RESULT 26, 2027-01-01 11:33:03). Here rclone stands still for 150 s before the file is opened.
    func testAnOpenThroughTheShareWaitsForMinutes() throws {
        try XCTSkipUnless(ShareServer.isInstalled, "Samba is not installed (brew install samba)")
        var drive = self.drive("slowopen")
        drive.bucket = "leftoverbucket"
        let want = try Data(contentsOf: Self.work.appendingPathComponent("store/leftoverbucket/leftover.bin"))
        let engine = try engine("slowopen", drive: drive)
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        let port = ShareServer.freePort(from: 14775), password = ShareServer.generatePassword()
        let server = try ShareServer(folder: engine.mountPoint, port: port, password: password,
                                     logs: Self.work.appendingPathComponent("slowopen-logs"))
        try server.start()
        defer { server.stop() }
        let mount = Self.work.appendingPathComponent("slowopen-mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let connected = Shell.run("/sbin/mount_smbfs", ["-o", "nobrowse",
            "//\(server.account):\(password)@127.0.0.1:\(port)/\(server.share)", mount.path])
        XCTAssertTrue(connected.succeeded, connected.error)
        defer { Shell.run("/sbin/umount", ["-f", mount.path]) }

        let rclone = try XCTUnwrap(Shell.run("/bin/ps", ["-Axo", "pid=,command="]).output.split(separator: "\n")
            .first { $0.contains("nfsmount") && $0.contains(engine.mountPoint.path) }
            .flatMap { Int32($0.split(separator: " ")[0]) })
        XCTAssertEqual(kill(rclone, SIGSTOP), 0)
        DispatchQueue.global().asyncAfter(deadline: .now() + 150) { kill(rclone, SIGCONT) }
        defer { kill(rclone, SIGCONT) }

        let began = Date()
        let file = open(mount.appendingPathComponent("leftover.bin").path, O_RDONLY)
        let failure = file < 0 ? String(cString: strerror(errno)) : nil
        let seconds = Date().timeIntervalSince(began)
        print("an open while rclone stands still: \(seconds) s, \(failure ?? "no error")")
        XCTAssertNil(failure, "the open failed after \(seconds) s")
        guard file >= 0 else { return }
        XCTAssertGreaterThan(seconds, 125, "the open did not wait, so this proves nothing")
        let got = FileHandle(fileDescriptor: file, closeOnDealloc: true).readDataToEndOfFile()
        XCTAssertTrue(got == want, "the file does not read back as it is in the bucket")
    }

    /// A read of a backup drive waits for the network for as long as it is gone. It must not keep the
    /// app from quitting meanwhile, and a drive without a backup keeps rclone's shorter wait.
    func testABackupDriveStopsWhileAReadWaitsForTheNetwork() throws {
        XCTAssertEqual(DriveEngine.offlineArguments(for: self.drive("plain")), [])
        let port = ShareServer.freePort(from: 14775)
        let network = Process()                                     // the way to the bucket, taken away below
        network.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        network.arguments = [URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/slow-relay.py").path, "\(port)", "\(Self.port)"]
        network.standardInput = Pipe()
        try network.run()
        defer { if network.isRunning { network.terminate() } }
        sleep(1)
        var drive = Drive(name: "offline", namespace: "tester", bucket: "leftoverbucket", cacheLimitGB: 1,
                          endpoint: "http://127.0.0.1:\(port)")
        drive.backup = BackupImage(imageName: "None.sparsebundle", volumeName: "HDNone", sizeGB: 1)
        let engine = try engine("offline", drive: drive)
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        XCTAssertTrue(Shell.run("/bin/ps", ["-Axo", "command="]).output.split(separator: "\n")
            .contains { $0.contains(engine.mountPoint.path) && $0.contains("--vfs-offline-wait 168h") })
        let path = engine.mountPoint.appendingPathComponent("leftover.bin").path
        network.terminate()
        network.waitUntilExit()

        let lock = NSLock()
        var ended = false
        Thread.detachNewThread {
            let file = open(path, O_RDONLY)
            var bytes = [UInt8](repeating: 0, count: 4096)
            _ = pread(file, &bytes, bytes.count, 0)
            lock.withLock { ended = true }
            if file >= 0 { close(file) }
        }
        sleep(20)
        XCTAssertFalse(lock.withLock { ended }, "the read did not wait for the network")
        let began = Date()
        engine.stop()
        let seconds = Date().timeIntervalSince(began)
        print("a drive with a waiting read stopped after \(seconds) s")
        XCTAssertLessThan(seconds, 60)
        XCTAssertFalse(engine.isMounted)
        wait("the read to end", seconds: 30) { lock.withLock { ended } }
    }

    /// On a slow connection the upload queue fills, and what Time Machine writes must slow down.
    /// Held back inside rclone, a flush of the backup disk stood still until enough had uploaded, and
    /// with it every call Samba made on that disk: "disk_free" took 178.70 s, the Mac dropped the
    /// share and the backup failed (RESULT 26, 2026-12-27 19:33). The whole chain, with a real slow
    /// upload: while a writer fills the queue and flushes, the share must keep answering.
    func testShareAnswersWhileTheUploadQueueIsFull() throws {
        try XCTSkipUnless(ShareServer.isInstalled, "Samba is not installed (brew install samba)")
        let mebibyte: Int64 = 1_048_576, limit = 256 * mebibyte   // the app: 2.5 GB or more
        let braked = ProcessInfo.processInfo.environment["HD_WITHOUT_BRAKE"] != "1"      // to see the failure
        var drive = self.drive("fullqueue")
        drive.backup = BackupImage(imageName: "Full.sparsebundle",
                                   volumeName: "HDFull-\(UUID().uuidString.prefix(6))", sizeGB: 4)
        let image = self.paths("fullqueue").imageURL(for: drive)!
        let key = Keychain.generateRecoveryKey()
        let engine = try engine("fullqueue", drive: drive)
        engine.writeBacklogBytes = limit
        engine.extraArguments = ["--bwlimit", "1M:off"]             // uploads only
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        try DiskImage.create(at: image, sizeGB: 4, volumeName: drive.backup!.volumeName, password: key)
        let volume = try DiskImage.attach(image, password: key, hidden: true)
        defer { try? DiskImage.detach(volume, force: true) }

        let port = ShareServer.freePort(from: 14495), password = ShareServer.generatePassword()
        let logs = Self.work.appendingPathComponent("fullqueue-logs")
        let server = try ShareServer(folder: volume.appendingPathComponent("TimeMachine"), port: port,
                                     password: password, logs: logs)
        server.slowOperationMilliseconds = 1000
        try server.start()
        defer { server.stop() }
        let mount = Self.work.appendingPathComponent("fullqueue-mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let connected = Shell.run("/sbin/mount_smbfs", ["-o", "nobrowse",
            "//\(server.account):\(password)@127.0.0.1:\(port)/\(server.share)", mount.path])
        XCTAssertTrue(connected.succeeded, connected.error)
        defer { Shell.run("/sbin/umount", ["-f", mount.path]) }

        let lock = NSLock()
        var going = true, written: Int64 = 0, failures: [String] = [], most: Int64 = 0
        var contents: [Int: Data] = [:]
        let ended = DispatchSemaphore(value: 0)
        let writer = Thread {                                   // like Time Machine's disk: 8 MB pieces, now and then a flush
            var number = 0
            while lock.withLock({ going }) {
                let path = mount.appendingPathComponent("piece-\(number)").path
                let piece = self.randomData(8)
                let file = open(path, O_RDWR | O_CREAT, 0o600)
                let count = file < 0 ? -1 : piece.withUnsafeBytes { write(file, $0.baseAddress, piece.count) }
                let flushed = number % 5 == 4 ? fcntl(file, F_FULLFSYNC) : 0
                if count != piece.count || flushed != 0 {
                    lock.withLock { failures.append("piece \(number): \(String(cString: strerror(errno)))") }
                } else { lock.withLock { written += Int64(count); contents[number] = piece } }
                if file >= 0 { close(file) }
                number += 1
            }
            ended.signal()
        }
        writer.start()
        // The time the server itself needs to answer: a new sign-in is served by its own process, so
        // ask on the Mac's connection, for names it cannot have cached.
        var slowest = 0.0, asked = 0, lowest = Double.infinity
        let end = Date().addingTimeInterval(180)
        while Date() < end {
            if let unsent = engine.uploadStatus()?.unsentBytes {
                most = max(most, unsent)
                if braked, let rate = server.hold(unsentBytes: unsent, limitBytes: limit) { lowest = min(lowest, rate) }
            }
            let began = Date()
            var info = stat()
            _ = stat(mount.appendingPathComponent("none-\(asked)").path, &info)
            slowest = max(slowest, Date().timeIntervalSince(began)); asked += 1
            usleep(500_000)
        }
        lock.withLock { going = false }
        XCTAssertEqual(ended.wait(timeout: .now() + 240), .success, "the writer never came back")
        let log = (try? FileManager.default.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent.hasPrefix("log") }
            .compactMap { try? String(contentsOf: $0, encoding: .isoLatin1) }.joined() ?? ""
        let calls = log.matches(of: #/VFS call "(\w+)" took unexpectedly long \(([\d.]+) seconds\)/#)
            .map { (String($0.1), Double($0.2) ?? 0) }.sorted { $0.1 > $1.1 }
        print("full queue: \(written / mebibyte) MiB written, most unsent \(most / mebibyte) MiB, lowest speed set \(lowest), slowest answer \(slowest) s of \(asked), slowest calls \(calls.prefix(4)), failures \(failures.prefix(3))")
        XCTAssertFalse(log.contains("bad message_id"), "Samba refused a request and closed the connection")
        XCTAssertEqual(failures, [])
        // The relay lets other requests overtake writes: all that was written must still be right,
        // through the share and on the backup disk under it.
        for (number, piece) in contents {
            XCTAssertTrue((try? Data(contentsOf: mount.appendingPathComponent("piece-\(number)"))) == piece, "piece \(number) through the share")
            XCTAssertTrue((try? Data(contentsOf: volume.appendingPathComponent("TimeMachine/piece-\(number)"))) == piece, "piece \(number) on the disk")
        }
        XCTAssertGreaterThan(most, limit / 2, "the queue never filled, so nothing was tested")
        XCTAssertLessThan(slowest, 20, "the share stood still; the Mac drops it after about 45 s")
        XCTAssertLessThan(calls.first?.1 ?? 0, 20, "a call on the backup disk stood still")
    }

    func testBackupShareAddressAndPasswordAreSafeInAnAddress() {
        XCTAssertEqual(ShareServer.shareName(port: 4455), "hd4455")
        let password = ShareServer.generatePassword()
        XCTAssertEqual(password.count, 28)
        XCTAssertTrue(password.allSatisfy { $0.isLetter || $0.isNumber })
        XCTAssertNotEqual(password, ShareServer.generatePassword())
    }

    /// The real thing, start to finish: Time Machine backs this Mac up into the test bucket.
    /// It needs a person (two administrator password prompts) and Full Disk Access for the
    /// program running the tests, so it runs only when HD_TIME_MACHINE_TEST=1 is set.
    /// It stops the backup after data has arrived and removes the destination again.
    func testTimeMachineBacksUpIntoTheBucket() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HD_TIME_MACHINE_TEST"] == "1",
                          "set HD_TIME_MACHINE_TEST=1 to run (asks for an administrator password twice)")
        try XCTSkipUnless(ShareServer.isInstalled, "Samba is not installed (brew install samba)")
        var drive = self.drive("tm")
        drive.backup = BackupImage(imageName: "TM.sparsebundle",
                                   volumeName: "HDTM-\(UUID().uuidString.prefix(6))", sizeGB: 100)
        let paths = self.paths("tm")
        let key = Keychain.generateRecoveryKey()
        let engine = try engine("tm", drive: drive)
        engine.start()
        wait("mount") { engine.state == .mounted }
        defer { engine.stop() }
        let image = paths.imageURL(for: drive)!
        try DiskImage.create(at: image, sizeGB: 100, volumeName: drive.backup!.volumeName, password: key)
        let volume = try DiskImage.attach(image, password: key, hidden: true)
        defer { try? DiskImage.detach(volume, force: true) }
        let port = ShareServer.freePort(from: 14555)
        let password = ShareServer.generatePassword()
        let server = try ShareServer(folder: volume.appendingPathComponent("TimeMachine"), port: port, password: password)
        server.logLevel = 3
        try server.start()
        defer { server.stop() }

        XCTAssertFalse(TimeMachine.hasShareDestination(port: port, share: server.share))
        try TimeMachine.addShareDestination(user: server.account, password: password, port: port, share: server.share)
        var removed = false
        defer {
            if !removed {
                TimeMachine.stopBackup(); sleep(15)
                try? TimeMachine.removeShareDestination(user: server.account, port: port, share: server.share)
            }
        }
        XCTAssertTrue(TimeMachine.hasShareDestination(port: port, share: server.share))

        let said = TimeMachine.startBackup(port: port, share: server.share)
        XCTAssertEqual(said.trimmingCharacters(in: .whitespacesAndNewlines), "", "tmutil startbackup complained")
        wait("Time Machine copies data", seconds: 300) { TimeMachine.progress().bytes > 200_000_000 }
        XCTAssertGreaterThan(TimeMachine.progress().bytes, 200_000_000)
        let bundles = try DiskImage.backupBundles(in: volume.appendingPathComponent("TimeMachine"))
        XCTAssertEqual(bundles.count, 1, "Time Machine makes one disk image for this Mac")
        let bands = Self.work.appendingPathComponent("store/testbucket/TM.sparsebundle/bands")
        wait("backup data reaches the bucket", seconds: 180) {
            ((try? FileManager.default.contentsOfDirectory(atPath: bands.path))?.count ?? 0) >= 20
        }
        XCTAssertGreaterThanOrEqual(try FileManager.default.contentsOfDirectory(atPath: bands.path).count, 20)

        TimeMachine.stopBackup()
        sleep(15)
        try TimeMachine.removeShareDestination(user: server.account, port: port, share: server.share)
        XCTAssertFalse(TimeMachine.hasShareDestination(port: port, share: server.share))   // really gone
        removed = true
        XCTAssertFalse(TimeMachine.hasShareDestination(port: port, share: server.share))
    }

    func testAToolThatNeverReturnsIsStoppedAtItsTimeLimit() {
        let started = Date()
        let result = Shell.run("/bin/sleep", ["60"], timeout: 1)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
        XCTAssertFalse(result.succeeded)
        XCTAssertTrue(Shell.run("/bin/echo", ["ok"], timeout: 5).succeeded)
    }

    /// Fake keys sent to Hugging Face's real gateway: the app must say the key ID is the problem.
    func testHuggingFaceRefusalNamesTheKeyID() throws {
        let drive = Drive(name: "Probe", namespace: "huggingface", bucket: "no-such-bucket-for-probing",
                          cacheLimitGB: 1, mountAtLogin: false, endpoint: nil)
        let fake = Credentials(accessKey: "HFAKnotARealKeyForProbing000", secretKey: "notarealsecretnotarealsecret")
        let problem = try XCTUnwrap(try DriveEngine.openProblem(drive, with: fake))
        XCTAssertTrue(problem.contains("does not recognize this access key ID"), problem)
        // With a log file, Hugging Face's full answer is kept and the keys are not in it.
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("hd-add-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: log) }
        _ = try DriveEngine.openProblem(drive, with: fake, log: log)
        let kept = try String(contentsOf: log, encoding: .utf8)
        XCTAssertTrue(kept.contains("InvalidAccessKeyId"), kept)
        XCTAssertFalse(kept.contains(fake.secretKey))
        XCTAssertFalse(kept.contains(fake.accessKey))
        XCTAssertFalse(try DriveEngine.canOpen(drive, with: fake))
    }

    func testKeyMixUpsAreNamedBeforeAskingHuggingFace() {
        XCTAssertNil(Credentials(accessKey: "HFAKEXAMPLE0001", secretKey: "s3cretS3cretS3cretS3cret").mixUpOnHuggingFace)
        XCTAssertTrue(Credentials(accessKey: "HFAKEXAMPLE0001", secretKey: "hf_abcdefghijklmnop").mixUpOnHuggingFace?
            .contains("access token") ?? false)
        XCTAssertTrue(Credentials(accessKey: "hf_abcdefghijklmnop", secretKey: "x").mixUpOnHuggingFace?
            .contains("access token") ?? false)
        XCTAssertTrue(Credentials(accessKey: "HFAKEXAMPLE0001", secretKey: "HFAKEXAMPLE0001").mixUpOnHuggingFace?
            .contains("secret access key field") ?? false)
        XCTAssertTrue(Credentials(accessKey: "AKIAEXAMPLE", secretKey: "s3cretS3cretS3cretS3cret").mixUpOnHuggingFace?
            .contains("starts with HFAK") ?? false)
    }

    /// The form address was checked by hand on 2026-12-08: Hugging Face opened its new-token
    /// form with this bucket selected and read and write permissions ticked.
    func testTokenFormIsFilledInForOneBucketOnly() {
        let url = Drive.tokenFormURL(namespace: "contextlab", bucket: "my-backup").absoluteString
        XCTAssertTrue(url.hasPrefix("https://huggingface.co/settings/tokens/new?"), url)
        XCTAssertTrue(url.contains("tokenType=fineGrained"), url)
        XCTAssertTrue(url.contains("repos=bucket:contextlab/my-backup"), url)
        XCTAssertTrue(url.contains("repoPermissions=repo.content.read"), url)
        XCTAssertTrue(url.contains("repoPermissions=repo.write"), url)
        XCTAssertFalse(url.contains("orgPermissions"), url)
        XCTAssertFalse(url.contains("ownUserPermissions"), url)
    }

    /// The progress shown while a drive comes up is counted from rclone's own log and cache.
    func testPreparationIsCountedFromTheLogAndTheCache() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hd-prep-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let records = folder.appendingPathComponent("vfsMeta/HD/bucket/bands")
        try FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
        for name in ["1", "2", "3"] { try Data("{}".utf8).write(to: records.appendingPathComponent(name)) }
        XCTAssertEqual(DriveEngine.savedFileCount(in: folder), 3)
        XCTAssertEqual(DriveEngine.savedFileCount(in: folder.appendingPathComponent("missing")), 0)

        let log = folder.appendingPathComponent("drive.log")
        let earlier = "2026/12/08 09:00:00 INFO  : bands/0: vfs cache: queuing for upload in 5s\n"
        try Data(earlier.utf8).write(to: log)
        let start = DriveEngine.size(of: log)
        let later = """
            2026/12/08 09:34:30 INFO  : bands/1: vfs cache: queuing for upload in 5s
            2026/12/08 09:34:31 INFO  : bands/1: Copied (new)
            2026/12/08 09:34:31 INFO  : bands/2: vfs cache: queuing for upload in 5s

            """
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd(); try handle.write(contentsOf: Data(later.utf8)); try handle.close()
        XCTAssertEqual(DriveEngine.filesChecked(in: log, from: start), 2)
        XCTAssertEqual(DriveEngine.filesChecked(in: log, from: 0), 3)
        XCTAssertEqual(Preparation(checked: 2, total: 3).fraction, 2.0 / 3.0, accuracy: 0.001)
    }

    /// With nothing using the share there is nothing to wait for, and no backup is stopped.
    func testLettingGoOfAShareNobodyUsesReturnsAtOnce() {
        XCTAssertFalse(TimeMachine.shareIsMounted(port: 14999, share: "hd14999"))
        let began = Date()
        XCTAssertTrue(TimeMachine.letGo(port: 14999, share: "hd14999", patience: 30))
        XCTAssertLessThan(Date().timeIntervalSince(began), 5)
    }

    /// Time Machine can quit and leave its disk open on the share (see the test of held writes). Then
    /// nobody will ever close it: quitting waited the whole 120 s, and the share was taken away under
    /// the open disk. The app must close the disk itself, then the share.
    func testADiskLeftOpenOnTheShareIsClosed() throws {
        try XCTSkipUnless(ShareServer.isInstalled, "Samba is not installed (brew install samba)")
        XCTAssertFalse(TimeMachine.progress().running, "a backup is running; this test would stop it")
        let port = ShareServer.freePort(from: 14735), password = ShareServer.generatePassword()
        let server = try ShareServer(folder: Self.work.appendingPathComponent("leftopen-folder"), port: port, password: password)
        try server.start()
        defer { server.stop() }
        let mount = Self.work.appendingPathComponent("leftopen-mount")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        let connected = Shell.run("/sbin/mount_smbfs", ["-o", "nobrowse",
            "//\(server.account):\(password)@127.0.0.1:\(port)/\(server.share)", mount.path])
        XCTAssertTrue(connected.succeeded, connected.error)
        defer { Shell.run("/sbin/umount", ["-f", mount.path]) }
        let image = mount.appendingPathComponent("Left.sparsebundle"), key = Keychain.generateRecoveryKey()
        try DiskImage.create(at: image, sizeGB: 1, volumeName: "HDLeft-\(UUID().uuidString.prefix(6))", password: key)
        let volume = try DiskImage.attach(image, password: key, hidden: true)
        defer { try? DiskImage.detach(volume, force: true) }
        let data = randomData(20)
        try data.write(to: volume.appendingPathComponent("last.bin"))

        XCTAssertTrue(TimeMachine.shareIsMounted(port: port, share: server.share))
        let began = Date()
        var said: [String] = []
        XCTAssertTrue(TimeMachine.letGo(port: port, share: server.share) { said.append($0) }, "\(said)")
        print("left open: closed after \(Date().timeIntervalSince(began)) s, \(said)")
        XCTAssertLessThan(Date().timeIntervalSince(began), 90)
        XCTAssertFalse(FileManager.default.fileExists(atPath: volume.path), "the disk is still open")
        XCTAssertFalse(TimeMachine.shareIsMounted(port: port, share: server.share))

        let again = Shell.run("/sbin/mount_smbfs", ["-o", "nobrowse",
            "//\(server.account):\(password)@127.0.0.1:\(port)/\(server.share)", mount.path])
        XCTAssertTrue(again.succeeded, again.error)
        let reopened = try DiskImage.attach(image, password: key, hidden: true)
        XCTAssertEqual(try Data(contentsOf: reopened.appendingPathComponent("last.bin")), data)
        try DiskImage.detach(reopened)
    }

    func testStoppingIsReadFromTimeMachinesStatus() {
        XCTAssertTrue(TimeMachine.isStopping(in: "    BackupPhase = Stopping;\n    Running = 1;"))
        XCTAssertFalse(TimeMachine.isStopping(in: "    BackupPhase = Copying;\n    Running = 1;"))
        XCTAssertFalse(TimeMachine.isStopping(in: "    Running = 0;"))
    }

    // MARK: - Folders: one drive per folder of a bucket

    func folderDrive(_ name: String, folder: String) -> Drive {
        Drive(name: name, namespace: "tester", bucket: "testbucket", folder: folder, cacheLimitGB: 1,
              endpoint: "http://127.0.0.1:\(Self.port)")
    }

    func testFolderLocationsAreParsed() throws {
        let whole = try Drive.parseBucketID("alice/backups")
        XCTAssertEqual(whole.namespace, "alice"); XCTAssertEqual(whole.bucket, "backups"); XCTAssertNil(whole.folder)
        let one = try Drive.parseBucketID("ContextLab/lab-backups/alice-mbp")
        XCTAssertEqual(one.namespace, "ContextLab"); XCTAssertEqual(one.bucket, "lab-backups")
        XCTAssertEqual(one.folder, "alice-mbp")
        XCTAssertEqual(try Drive.parseBucketID("a/b/c").folder, "c")
        XCTAssertEqual(try Drive.parseBucketID(" hf://buckets/Org/b.1/macs/alice_2 ").folder, "macs/alice_2")
        XCTAssertEqual(try Drive.parseBucketID("https://huggingface.co/buckets/Org/b/x/y/z").folder, "x/y/z")
        XCTAssertEqual(try Drive.parseBucketID("huggingface.co/buckets/Org/b/x").bucket, "b")
        for bad in ["a/b/", "a/b//c", "a//c", "a/b/c d", "a/b/c/", "a/b/.", "a/b/..", "a/b/../c", "a/b/c?d", "/a/b/c"] {
            XCTAssertThrowsError(try Drive.parseBucketID(bad), bad)
        }
        let drive = folderDrive("loc", folder: "macs/alice")
        XCTAssertEqual(drive.bucketID, "tester/testbucket")              // privacy, token and endpoint are per bucket
        XCTAssertEqual(drive.location, "tester/testbucket/macs/alice")
        XCTAssertEqual(drive.remotePath, "testbucket/macs/alice")
        XCTAssertEqual(self.drive("loc").location, "tester/testbucket")
        XCTAssertEqual(self.drive("loc").remotePath, "testbucket")
    }

    /// Which drives would mount the same files: one inside (or equal to) the other.
    func testOverlappingLocationsAreFound() {
        let bucket = drive("w"), alice = folderDrive("a", folder: "macs/alice")
        let deeper = folderDrive("d", folder: "macs/alice/photos"), bob = folderDrive("b", folder: "macs/bob")
        let lookalike = folderDrive("l", folder: "macs/alice2")
        XCTAssertTrue(bucket.overlaps(alice)); XCTAssertTrue(alice.overlaps(bucket))
        XCTAssertTrue(alice.overlaps(deeper)); XCTAssertTrue(deeper.overlaps(alice))
        XCTAssertTrue(alice.overlaps(alice))
        XCTAssertFalse(alice.overlaps(bob)); XCTAssertFalse(alice.overlaps(lookalike))
        let otherBucket = Drive(name: "o", namespace: "tester", bucket: "testbucket2")
        XCTAssertFalse(bucket.overlaps(otherBucket))
        let otherOwner = Drive(name: "o", namespace: "someone", bucket: "testbucket", folder: "macs/alice")
        XCTAssertFalse(alice.overlaps(otherOwner))
    }

    /// A list written by a version without folders (no "folder" key) still loads, as whole-bucket
    /// drives; and a folder is saved and read back.
    func testDriveListFromBeforeFoldersStillLoads() throws {
        let paths = paths("oldlist")
        try FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
        let old = """
            [
              {
                "backup" : {
                  "imageName" : "TimeMachine.sparsebundle",
                  "sharePort" : 4460,
                  "sizeGB" : 4000,
                  "volumeName" : "Old Backup"
                },
                "bucket" : "old-bucket",
                "cacheLimitGB" : 50,
                "id" : "11111111-2222-3333-4444-555555555555",
                "mountAtLogin" : true,
                "name" : "Old",
                "namespace" : "someone"
              }
            ]
            """
        try old.write(to: paths.root.appendingPathComponent("drives.json"), atomically: true, encoding: .utf8)
        let store = DriveStore(paths: paths, keychain: Keychain(service: "com.contextlab.hugging-drive.tests"))
        let loaded = store.load()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.name, "Old")
        XCTAssertEqual(loaded.first?.bucket, "old-bucket")
        XCTAssertNil(loaded.first?.folder)
        XCTAssertEqual(loaded.first?.remotePath, "old-bucket")
        XCTAssertEqual(loaded.first?.backup?.sharePort, 4460)

        let folder = folderDrive("newlist", folder: "macs/alice")
        try store.save(loaded + [folder])
        XCTAssertEqual(store.load(), loaded + [folder])
        let text = try String(contentsOf: paths.root.appendingPathComponent("drives.json"))
        XCTAssertTrue(text.contains("\"folder\" : \"macs\\/alice\""), text)
    }

    /// A folder drive keeps its files in its folder of the bucket, not at the bucket's top.
    func testFolderDriveWritesIntoItsFolder() throws {
        let drive = folderDrive("folder", folder: "macs/alice")
        var engine = try engine("folder", drive: drive)
        engine.start()
        wait("mount") { engine.state == .mounted }
        let data = randomData(3)
        try data.write(to: engine.mountPoint.appendingPathComponent("in-folder.bin"))
        let stored = store.appendingPathComponent("macs/alice/in-folder.bin")
        wait("upload") { FileManager.default.fileExists(atPath: stored.path) }
        wait("queue empty") { engine.uploadStatus()?.pending == 0 }
        XCTAssertEqual(try Data(contentsOf: stored), data)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.appendingPathComponent("in-folder.bin").path))
        // The leftover-mount check tells the folder's rclone from one serving the whole bucket.
        let mountPoint = engine.mountPoint.path
        XCTAssertEqual(DriveEngine.mountProcesses(remote: "testbucket/macs/alice", mountPoint: mountPoint).count, 1)
        XCTAssertEqual(DriveEngine.mountProcesses(remote: "testbucket", mountPoint: mountPoint).count, 0)
        XCTAssertEqual(DriveEngine.mountProcesses(remote: "testbucket/macs", mountPoint: mountPoint).count, 0)
        engine.stop()

        // Read back from the bucket alone.
        try FileManager.default.removeItem(at: paths("folder").cache(for: drive))
        engine = try self.engine("folder", drive: drive)
        engine.start()
        wait("remount") { engine.state == .mounted }
        XCTAssertEqual(try Data(contentsOf: engine.mountPoint.appendingPathComponent("in-folder.bin")), data)
        engine.stop()
        XCTAssertEqual(DriveEngine.mountProcesses(remote: "testbucket/macs/alice", mountPoint: mountPoint).count, 0)
    }

    /// Two drives for two folders of one bucket each see only their own files.
    func testFolderDrivesOfOneBucketAreIndependent() throws {
        let first = try engine("sibling-a", drive: folderDrive("sibling-a", folder: "lab/a"))
        let second = try engine("sibling-b", drive: folderDrive("sibling-b", folder: "lab/b"))
        first.start(); second.start()
        wait("mounts") { first.state == .mounted && second.state == .mounted }
        try "from a".write(to: first.mountPoint.appendingPathComponent("a.txt"), atomically: false, encoding: .utf8)
        try "from b".write(to: second.mountPoint.appendingPathComponent("b.txt"), atomically: false, encoding: .utf8)
        wait("uploads") {
            FileManager.default.fileExists(atPath: self.store.appendingPathComponent("lab/a/a.txt").path)
                && FileManager.default.fileExists(atPath: self.store.appendingPathComponent("lab/b/b.txt").path)
        }
        wait("queues empty") { first.uploadStatus()?.pending == 0 && second.uploadStatus()?.pending == 0 }
        first.stop(); second.stop()
        // Mounted again with empty caches, each lists only what is in its own folder.
        for name in ["sibling-a", "sibling-b"] { try FileManager.default.removeItem(at: paths(name).caches) }
        let again = [try engine("sibling-a", drive: folderDrive("sibling-a", folder: "lab/a")),
                     try engine("sibling-b", drive: folderDrive("sibling-b", folder: "lab/b"))]
        for engine in again { engine.start() }
        wait("remounts") { again.allSatisfy { $0.state == .mounted } }
        func visible(_ engine: DriveEngine) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: engine.mountPoint.path)
                .filter { !$0.hasPrefix(".") }.sorted()
        }
        XCTAssertEqual(try visible(again[0]), ["a.txt"])
        XCTAssertEqual(try visible(again[1]), ["b.txt"])
        XCTAssertEqual(try String(contentsOf: again[1].mountPoint.appendingPathComponent("b.txt")), "from b")
        for engine in again { engine.stop() }
    }

    /// A folder nobody has written to yet does not exist in the bucket: the keys are still
    /// accepted for it, it mounts empty, and the first file creates it. A folder that exists
    /// passes the same check.
    func testNewAndExistingFoldersPassTheKeyCheckAndMount() throws {
        let name = "new-\(UUID().uuidString.prefix(8))"
        let fresh = folderDrive("fresh", folder: "macs/\(name)")
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.appendingPathComponent("macs/\(name)").path))
        XCTAssertNil(try DriveEngine.openProblem(fresh, with: Self.credentials))
        XCTAssertFalse(try DriveEngine.canOpen(fresh, with: Credentials(accessKey: "nope", secretKey: "nope")))
        let engine = try engine("fresh", drive: fresh)
        engine.start()
        wait("mount") { engine.state == .mounted }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: engine.mountPoint.path)
                        .filter { !$0.hasPrefix(".") }, [])
        try "first".write(to: engine.mountPoint.appendingPathComponent("first.txt"), atomically: false, encoding: .utf8)
        let stored = store.appendingPathComponent("macs/\(name)/first.txt")
        wait("upload") { FileManager.default.fileExists(atPath: stored.path) }
        wait("queue empty") { engine.uploadStatus()?.pending == 0 }
        engine.stop()

        // Now the folder exists; another drive for it passes the check and sees the file.
        let existing = folderDrive("existing", folder: "macs/\(name)")
        XCTAssertNil(try DriveEngine.openProblem(existing, with: Self.credentials))
        let other = try self.engine("existing", drive: existing)
        other.start()
        wait("mount existing") { other.state == .mounted }
        XCTAssertEqual(try String(contentsOf: other.mountPoint.appendingPathComponent("first.txt")), "first")
        other.stop()
    }

    /// A backup disk made in one Mac's folder is not seen by a drive for a sibling folder, so that
    /// Mac is offered its own setup rather than a restore of the other's disk.
    func testBackupDiskInAFolderIsNotSeenFromASiblingFolder() throws {
        var alice = folderDrive("tm-alice", folder: "tm/alice")
        alice.backup = BackupImage(volumeName: "HDTest-\(UUID().uuidString.prefix(6))", sizeGB: 1)
        let password = Keychain.generateRecoveryKey()
        let engine = try engine("tm-alice", drive: alice)
        engine.start()
        wait("mount") { engine.state == .mounted }
        let image = paths("tm-alice").imageURL(for: alice)!
        try DiskImage.create(at: image, sizeGB: 1, volumeName: alice.backup!.volumeName, password: password)
        wait("uploads", seconds: 120) { engine.uploadStatus()?.pending == 0 }
        let bands = store.appendingPathComponent("tm/alice/TimeMachine.sparsebundle/bands")
        XCTAssertTrue(FileManager.default.fileExists(atPath: bands.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.appendingPathComponent("TimeMachine.sparsebundle").path))

        var bob = folderDrive("tm-bob", folder: "tm/bob")
        bob.backup = alice.backup                                         // same disk name, other folder
        let sibling = try self.engine("tm-bob", drive: bob)
        sibling.start()
        wait("sibling mount") { sibling.state == .mounted }
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths("tm-bob").imageURL(for: bob)!.path))
        sibling.stop()
        engine.stop()

        // A drive for alice's own folder on "another Mac" does find it, to restore from.
        var elsewhere = alice
        elsewhere.name = "tm-alice-2"
        let again = try self.engine("tm-alice-2", drive: elsewhere)
        again.start()
        wait("same folder mount") { again.state == .mounted }
        XCTAssertTrue(FileManager.default.fileExists(atPath: paths("tm-alice-2").imageURL(for: elsewhere)!.path))
        again.stop()
    }
}
