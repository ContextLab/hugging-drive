import XCTest
import CryptoKit
import WebKit
import SwiftUI
@testable import HuggingDrive
@testable import HuggingDriveCore

/// The actions behind the app's buttons, run for real: a local S3 server, real mounts,
/// the real keychain (test service), a real encrypted disk. Only the macOS administrator
/// prompt that adds a Time Machine destination is left out, since it needs a person.
@MainActor
final class AppFlowTests: XCTestCase {
    static let port = 18442
    static let work = FileManager.default.temporaryDirectory
        .appendingPathComponent("hugging-drive-app-tests-\(UUID().uuidString.prefix(8))")
    static var server = Process()

    override class func setUp() {
        for bucket in ["appbucket", "labbucket", "killbucket", "stillbucket", "movebucket", "closingbucket", "quitbucket", "removebucket1", "removebucket2", "removebucket3"] {
            try! FileManager.default.createDirectory(at: work.appendingPathComponent("store/\(bucket)"),
                                                     withIntermediateDirectories: true)
        }
        server.executableURL = URL(fileURLWithPath: Shell.rclone!)
        server.arguments = ["serve", "s3", "--addr", "127.0.0.1:\(port)", "--auth-key", "appkey,appsecret12345",
                            work.appendingPathComponent("store").path]
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        try! server.run()
        sleep(2)
    }

    override class func tearDown() {
        let leftovers = Shell.run("/bin/ps", ["-Axo", "command="]).output
            .split(separator: "\n").filter { $0.contains("nfsmount") && $0.contains(work.path) }
        XCTAssertEqual(leftovers.count, 0, "mounts left running: \(leftovers)")
        server.terminate()
        server.waitUntilExit()
        try? FileManager.default.removeItem(at: work)
    }

    func store(_ name: String) -> DriveStore {
        let base = Self.work.appendingPathComponent(name)
        return DriveStore(paths: DrivePaths(root: base.appendingPathComponent("support"),
                                            caches: base.appendingPathComponent("caches"),
                                            logs: base.appendingPathComponent("logs"),
                                            mounts: base.appendingPathComponent("mounts")),
                          keychain: Keychain(service: "com.contextlab.hugging-drive.tests"))
    }

    var models: [AppModel] = []
    static let firstSharePort = 24455

    func model(_ name: String) -> AppModel {
        // Shares on ports of the tests' own: with the installed app quit, the customary port
        // (4455) is free, and a test share there would be the address of the real Time Machine
        // destination, which Time Machine then connects to (seen 2026-12-15 14:23:04).
        let model = AppModel(store: store(name), endpoint: "http://127.0.0.1:\(Self.port)",
                             loginItem: LoginItem(directory: Self.work.appendingPathComponent("agents-\(name)")),
                             firstSharePort: Self.firstSharePort)
        models.append(model)
        return model
    }

    // A test that fails part-way must still leave nothing mounted.
    override func tearDown() async throws {
        for model in models {
            model.unmountAll()
            for drive in model.drives { model.store.deleteSecrets(for: drive) }
        }
        models = []
    }

    func wait(_ what: String, seconds: TimeInterval = 60, until condition: @escaping @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline { try? await Task.sleep(nanoseconds: 200_000_000) }
        XCTAssertTrue(condition(), "timed out waiting for: \(what)")
    }

    /// The About window links to the source and the lab. Rendered to a PNG for a look:
    /// set HD_RENDER_DIR to keep it.
    func testAboutWindowLinksToTheSourceAndTheLab() throws {
        XCTAssertEqual(AboutView.repository.absoluteString, "https://github.com/ContextLab/hugging-drive")
        XCTAssertEqual(AboutView.lab.absoluteString, "https://context-lab.com")
        let renderer = ImageRenderer(content: AboutView().environment(\.colorScheme, .light).background(.white))
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.nsImage)
        XCTAssertEqual(image.size.width, 380, accuracy: 1)
        if let dir = ProcessInfo.processInfo.environment["HD_RENDER_DIR"],
           let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("about.png"))
        }
    }

    /// Time Machine's own report, as the Time Machine card words it.
    func testBackupProgressLineUsesTimeMachinesOwnNumbers() {
        let status = TimeMachineStatus(parsing: """
        Backup session status:
        {
            BackupPhase = Copying;
            DestinationID = "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70";
            Progress =     {
                Percent = "0.3360381892822079";
                TimeRemaining = "20213.20112705596";
                bytes = 252928831488;
                files = 2792954;
                totalBytes = 1525227376640;
                totalFiles = 13700729;
            };
            Running = 1;
        }
        """)
        XCTAssertEqual(DriveDetail.backupDetail(status),
                       "Copying files (33%) · this session: 252.93 GB, 2,792,954 files · whole backup: 1.53 TB, 13,700,729 files · estimated time remaining: 5 hr, 37 min")
        var checking = TimeMachineStatus()
        checking.running = true; checking.phase = "FindingChanges"
        XCTAssertEqual(DriveDetail.backupDetail(checking), "Finding changes")
        var noEstimate = status
        noEstimate.secondsRemaining = nil                      // Time Machine has not said yet
        XCTAssertEqual(DriveDetail.backupDetail(noEstimate),
                       "Copying files (33%) · this session: 252.93 GB, 2,792,954 files · whole backup: 1.53 TB, 13,700,729 files")

        // A backup that resumed an interrupted one (2026-12-10 06:56): 674 GB were carried over
        // without being counted, so only Time Machine's percentage covers them.
        let resumed = TimeMachineStatus(parsing: """
        Backup session status:
        {
            BackupPhase = Copying;
            ClientID = "com.apple.backupd";
            DateOfStateChange = "2026-12-10 10:04:43 +0000";
            DestinationID = "5AE97FEB-E882-4FEF-B1DD-5E635EEFAE70";
            DestinationMountPoint = "/Volumes/Backups of hypernet 12";
            FirstBackup = 1;
            FractionOfProgressBar = "0.9";
            Progress =     {
                Percent = "0.4008459106873754";
                TimeRemaining = "8749.102006573585";
                "_raw_Percent" = "0.4008459106873754";
                "_raw_totalBytes" = 1509134860288;
                bytes = 10052034560;
                files = 219791;
                totalBytes = 1509134860288;
                totalFiles = 14766771;
            };
            Running = 1;
            attemptOptions = 18;
        }
        """)
        XCTAssertEqual(DriveDetail.backupDetail(resumed),
                       "Copying files (40%) · this session: 10.05 GB, 219,791 files · whole backup: 1.51 TB, 14,766,771 files · estimated time remaining: 2 hr, 26 min")
    }

    /// Each step of an update, as the card at the top of the window says it: no button to press
    /// once it has started, a bar that follows the build, and the restart without asking.
    func testUpdateCardWalksThroughEachStep() {
        XCTAssertNil(UpdateCard.content(.none))
        XCTAssertNil(UpdateCard.content(.checking))
        XCTAssertNil(UpdateCard.content(.upToDate))
        XCTAssertEqual(UpdateCard.content(.confirmedUpToDate)?.title, "Hugging Drive is up to date")
        XCTAssertEqual(UpdateCard.content(.confirmedUpToDate)?.button, "OK")
        let one = UpdateCard.content(.available(behindBy: 1))
        XCTAssertEqual(one?.title, "A new version of Hugging Drive is available")
        XCTAssertTrue(one?.detail.hasPrefix("1 change since this version.") == true, one?.detail ?? "")
        XCTAssertEqual(UpdateCard.content(.available(behindBy: 3))?.button, "Update")
        XCTAssertNil(UpdateCard.content(.available(behindBy: 3))?.progress)

        let compiling = Updater.BuildProgress().after("==> Compiling").after("[40/80] Compiling HuggingDriveCore Engine.swift")
        let building = UpdateCard.content(.building(compiling))
        XCTAssertNil(building?.button)
        XCTAssertEqual(building?.detail, "Compiling… 64%")
        XCTAssertEqual(building?.progress ?? 0, 0.635, accuracy: 0.001)

        let restarting = UpdateCard.content(.ready(URL(fileURLWithPath: "/tmp/x.app")))
        XCTAssertNil(restarting?.button)
        XCTAssertEqual(restarting?.progress, 1)
        XCTAssertTrue(restarting?.detail.hasPrefix("Restarting into the new version.") == true)

        XCTAssertEqual(UpdateCard.content(.failed("Could not reach GitHub."))?.detail, "Could not reach GitHub.")
        XCTAssertEqual(UpdateCard.content(.failed("x"))?.button, "Try Again")
    }

    /// Between backups the card says when the last one to this drive finished.
    func testTimeMachineCardSaysWhenTheLastBackupFinished() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let now = ISO8601DateFormatter().date(from: "2026-12-12T17:40:00Z")!       // 12:40 in New York
        let today = ISO8601DateFormatter().date(from: "2026-12-12T17:17:19Z")!
        let yesterday = ISO8601DateFormatter().date(from: "2026-12-11T14:30:02Z")!
        let older = ISO8601DateFormatter().date(from: "2026-12-01T14:30:02Z")!
        let time = { (date: Date) in date.formatted(date: .omitted, time: .shortened) }
        XCTAssertEqual(DriveDetail.readyLine(lastBackup: nil, now: now, calendar: calendar),
                       "Backing up to this drive. No backup has finished yet.")
        XCTAssertEqual(DriveDetail.readyLine(lastBackup: today, now: now, calendar: calendar),
                       "Backing up to this drive. Last backup finished today at \(time(today)).")
        XCTAssertEqual(DriveDetail.readyLine(lastBackup: yesterday, now: now, calendar: calendar),
                       "Backing up to this drive. Last backup finished yesterday at \(time(yesterday)).")
        XCTAssertTrue(DriveDetail.readyLine(lastBackup: older, now: now, calendar: calendar)
                        .hasSuffix("at \(time(older))."))
        // Read from Time Machine's own record, as the app does
        let record = DestinationRecord(preferences: try! PropertyListSerialization.data(fromPropertyList: [
            "Destinations": [["DestinationID": "X", "RESULT": 0, "SnapshotDates": [yesterday, today]]]], format: .xml, options: 0),
                                       destinationID: "X")
        XCTAssertEqual(record?.completed.last, today)
    }

    /// When no backup runs because the app is waiting, the card says so and that it needs nobody.
    func testTimeMachineCardSaysWhenTheAppWillGoOnByItself() {
        let now = Date()
        XCTAssertNil(DriveDetail.waitingLine(paused: false, retryAt: nil, now: now))
        XCTAssertEqual(DriveDetail.waitingLine(paused: false, retryAt: now, waitsForConnection: true, now: now),
                       "The last backup did not finish. The connection is very slow; trying again when it is faster.")
        XCTAssertEqual(DriveDetail.waitingLine(paused: false, retryAt: nil, damaged: true, now: now),
                       "Time Machine checked this backup, found it damaged and will not add to it. It needs a new backup.")
        XCTAssertEqual(DriveDetail.waitingLine(paused: true, retryAt: now.addingTimeInterval(300), now: now),
                       "Paused while uploads catch up. It goes on by itself.")
        XCTAssertEqual(DriveDetail.waitingLine(paused: false, retryAt: now, now: now),
                       "The last backup did not finish. Trying again now.")
        let later = now.addingTimeInterval(900)
        XCTAssertEqual(DriveDetail.waitingLine(paused: false, retryAt: later, now: now),
                       "The last backup did not finish. Trying again at \(later.formatted(date: .omitted, time: .shortened)).")
    }

    /// While paused, the card shows what is left to send and when the backup goes on (2026-12-11
    /// 08:10: 14.1 GB unsent, rclone sending at 10.59 MB/s, resuming at 10 GB of a 20 GB cache).
    func testPausedCardSaysWhatIsLeftToSendAndWhenTheBackupGoesOn() {
        let resume = Int64(20 * 1_000_000_000 * DiskGuard.resumeFraction)
        var status = UploadStatus(inProgress: 4, queued: 2154, cacheBytes: 19_996_000_000,
                                  unsentBytes: 14_100_000_000, bytesPerSecond: 10_590_000)
        XCTAssertEqual(DriveDetail.waitingLine(paused: true, retryAt: nil, uploads: status, resumeBytes: resume),
                       "Paused while uploads catch up: 14.1 GB still to send. The backup goes on by itself at 10 GB, in about 6 min, 27 sec.")
        XCTAssertEqual(DriveDetail.sendingLine(status, cacheLimitGB: 20),
                       "New files are safe on this Mac: 14.1 GB still to send to the bucket, at 10.6 MB/s. Cache: 20 GB of 20 GB.")
        status.unsentBytes = 9_880_000_000
        XCTAssertEqual(DriveDetail.waitingLine(paused: true, retryAt: nil, uploads: status, resumeBytes: resume),
                       "Uploads have caught up: the backup goes on in a moment.")
        // No speed yet (rclone just started): no time is guessed.
        status.unsentBytes = 14_100_000_000; status.bytesPerSecond = nil
        XCTAssertEqual(DriveDetail.waitingLine(paused: true, retryAt: nil, uploads: status, resumeBytes: resume),
                       "Paused while uploads catch up: 14.1 GB still to send. The backup goes on by itself at 10 GB.")
        XCTAssertEqual(DriveDetail.sendingLine(status, cacheLimitGB: 20),
                       "New files are safe on this Mac: 14.1 GB still to send to the bucket. Cache: 20 GB of 20 GB.")
    }

    /// A cache limited for lack of space says so, with the limit chosen; a backup
    /// paused for space says when it goes on (2026-12-13: macOS purged at about 15 GB free).
    func testCardSaysWhenSpaceLimitsTheCacheOrPausesTheBackup() {
        let gb: Int64 = 1_000_000_000
        let tight = DiskGuard.fitCache(chosenGB: 50, freeBytes: 31 * gb, cachedBytes: 12 * gb)
        XCTAssertEqual(DriveDetail.cacheLimitLine(tight),
                       "Cache limited to 18 GB of 50 GB: this Mac has only 31 GB free.")
        XCTAssertNil(DriveDetail.cacheLimitLine(DiskGuard.fitCache(chosenGB: 50, freeBytes: 500 * gb, cachedBytes: 0)))
        XCTAssertNil(DriveDetail.cacheLimitLine(nil))
        let status = UploadStatus(inProgress: 1, queued: 3, cacheBytes: 17_500_000_000, unsentBytes: 2_000_000_000)
        XCTAssertEqual(DriveDetail.sendingLine(status, cacheLimitGB: tight.limitGB),
                       "New files are safe on this Mac: 2 GB still to send to the bucket. Cache: 17.5 GB of 18 GB.")
        // Paused with little space: the space is what it waits for.
        XCTAssertEqual(DriveDetail.waitingLine(paused: true, retryAt: nil, uploads: status, resumeBytes: 9 * gb,
                                               freeBytes: 19_400_000_000),
                       "Paused while this Mac is low on space: 19.4 GB is free. The backup goes on by itself once 25 GB is free.")
        XCTAssertEqual(DriveDetail.waitingLine(paused: true, retryAt: nil, uploads: status, resumeBytes: 9 * gb,
                                               freeBytes: 24_900_000_000),
                       "Paused while this Mac is low on space: 24.9 GB is free. The backup goes on by itself once 25 GB is free.")
        // Space is back: the uploads rule speaks.
        XCTAssertEqual(DriveDetail.waitingLine(paused: true, retryAt: nil, uploads: status, resumeBytes: 9 * gb,
                                               freeBytes: 25 * gb),
                       "Uploads have caught up: the backup goes on in a moment.")
    }

    /// No "(estimated time remaining: estimating…)": the parenthesis appears with the estimate.
    func testCheckingLineShowsTimeLeftOnlyOnceItIsKnown() {
        let progress = Preparation(checked: 410, total: 46_948)
        XCTAssertEqual(DriveDetail.checkingLine(progress, secondsLeft: nil),
                       "Checking 410 of 46,948 files; upload is proceeding in parallel. Drive will appear when this is done.")
        XCTAssertEqual(DriveDetail.checkingLine(progress, secondsLeft: 4_080),
                       "Checking 410 of 46,948 files (estimated time remaining: 1 hr, 8 min); upload is proceeding in parallel. Drive will appear when this is done.")
    }

    /// The sidebar's Edit mode removes several drives at once, after one confirmation.
    func testSeveralDrivesAreRemovedTogetherAndTheirBucketsKept() async throws {
        let model = model("remove")
        for bucket in ["removebucket1", "removebucket2", "removebucket3"] {
            let problem = await model.addDrive(bucketText: "tester/\(bucket)", accessKey: "appkey",
                                               secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
            XCTAssertNil(problem)
        }
        XCTAssertEqual(model.drives.count, 3)
        for drive in model.drives { await wait("mount \(drive.name)") { model.state(drive) == .mounted } }
        let kept = model.drives[1]
        let file = model.mountPoint(kept).appendingPathComponent("kept.txt")
        try "still here".write(to: file, atomically: false, encoding: .utf8)
        let gone = [model.drives[0], model.drives[2]]
        try "in the bucket".write(to: model.mountPoint(gone[0]).appendingPathComponent("left.txt"),
                                  atomically: false, encoding: .utf8)
        let bucketFile = Self.work.appendingPathComponent("store/removebucket1/left.txt")
        await wait("upload") { FileManager.default.fileExists(atPath: bucketFile.path) }
        model.selection = gone[0].id

        model.remove(gone)

        XCTAssertEqual(model.drives.map(\.id), [kept.id])
        XCTAssertEqual(model.store.load().map(\.id), [kept.id])
        XCTAssertEqual(model.selection, kept.id)
        for drive in gone {
            XCTAssertNil(model.store.credentials(for: drive))
            XCTAssertEqual(model.state(drive), .stopped)
        }
        XCTAssertNotNil(model.store.credentials(for: kept))
        XCTAssertEqual(model.state(kept), .mounted)
        await wait("unmounted") {
            !Shell.run("/sbin/mount", []).output.contains(model.mountPoint(gone[0]).path)
                && !Shell.run("/sbin/mount", []).output.contains(model.mountPoint(gone[1]).path)
        }
        XCTAssertEqual(try String(contentsOf: bucketFile), "in the bucket")   // the bucket is untouched
        XCTAssertEqual(try String(contentsOf: file), "still here")
    }

    /// The key finder runs in a real web view. The page here is our own stand-in: Hugging
    /// Face's signed-in page cannot be loaded in a test, so its real layout is not covered.
    func testKeyFinderWaitsForBothKeys() async throws {
        let view = WKWebView(frame: .zero)
        func find(in html: String) async throws -> (String, String)? {
            // Wait for this page, not the last one: the last page also says "complete" until the
            // new one replaces it, and under load the finder ran on it (2026-12-14 08:43, full suite).
            let marker = "page-" + UUID().uuidString
            view.loadHTMLString(html + "<i id=\"\(marker)\"></i>", baseURL: nil)
            for _ in 0..<100 {
                try await Task.sleep(nanoseconds: 100_000_000)
                let ready = "document.readyState == 'complete' && !!document.getElementById('\(marker)')"
                if (try? await view.evaluateJavaScript(ready) as? Bool) == true { break }
            }
            return TokenPage.keys(fromFinderResult: try? await view.evaluateJavaScript(TokenPage.finder))
        }
        // A token list that only shows which access key id a token has: nothing to take yet.
        let listed = try await find(in: "<body><p>my-token hf_abcdefghijklmnopqrstuvwxyz012345 HFAKEXAMPLE0001</p></body>")
        XCTAssertNil(listed)
        // The dialog with the new pair.
        let pair = try await find(in: """
            <body><p>hf_abcdefghijklmnopqrstuvwxyz012345</p>
            <div role="dialog"><input value="HFAKEXAMPLE0002"><input value="s3cretS3cretS3cretS3cretS3cret+/=">
            </div></body>
            """)
        XCTAssertEqual(pair?.0, "HFAKEXAMPLE0002")
        XCTAssertEqual(pair?.1, "s3cretS3cretS3cretS3cretS3cret+/=")
        // Other long values on the page (a hidden form field, a value elsewhere) are not the secret.
        let decoys = try await find(in: """
            <body><form><input type="hidden" name="csrf" value="DECOYdecoyDECOYdecoyDECOYdecoy01"></form>
            <div><input value="OTHERotherOTHERotherOTHERother02"></div>
            <div role="dialog"><div><span>HFAKEXAMPLE0003</span></div>
            <div><input readonly value="realSecretRealSecretRealSecret03"></div></div></body>
            """)
        XCTAssertEqual(decoys?.0, "HFAKEXAMPLE0003")
        XCTAssertEqual(decoys?.1, "realSecretRealSecretRealSecret03")
        // Two candidates beside the id: the app does not guess.
        let unclear = try await find(in: """
            <body><div role="dialog"><input value="HFAKEXAMPLE0004">
            <input value="firstFirstFirstFirstFirstFirst04"><input value="secondSecondSecondSecondSecond04"></div></body>
            """)
        XCTAssertNil(unclear)
    }

    func testAddDriveRejectsBadInputWithAMessageAndSavesNothing() async {
        let model = model("reject")
        let badName = await model.addDrive(bucketText: "not a bucket", accessKey: "appkey",
                                           secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNotNil(badName)
        let badKeys = await model.addDrive(bucketText: "tester/appbucket", accessKey: "appkey",
                                           secretKey: "wrong", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertEqual(badKeys?.contains("did not accept these keys"), true)
        XCTAssertTrue(model.drives.isEmpty)
        XCTAssertTrue(model.store.load().isEmpty)
    }

    /// Add a drive, write to it, set up the backup disk, quit, then restore on a "new Mac"
    /// (a second model with an empty store and cache) using only the keys and recovery key.
    func testAddDriveThenBackupDiskThenRestoreElsewhere() async throws {
        let model = model("first")
        let problem = await model.addDrive(bucketText: "tester/appbucket", accessKey: "appkey",
                                           secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(problem)
        let drive = try XCTUnwrap(model.drives.first)
        XCTAssertEqual(model.selection, drive.id)
        XCTAssertNotNil(model.store.credentials(for: drive))             // keys are in the keychain
        await wait("mount") { model.state(drive) == .mounted }
        XCTAssertEqual(model.statusLine(drive), "Mounted")

        // A file written through Finder's path reaches the bucket.
        try Data("hello".utf8).write(to: model.mountPoint(drive).appendingPathComponent("note.txt"))
        let stored = Self.work.appendingPathComponent("store/appbucket/note.txt")
        await wait("upload") { FileManager.default.fileExists(atPath: stored.path) }

        // The mounted drive carries the drive icon, so Finder and the desktop show it.
        let icon = model.mountPoint(drive).appendingPathComponent(".VolumeIcon.icns")
        await wait("volume icon") { FileManager.default.fileExists(atPath: icon.path) }
        // Finder's "has a custom icon" flag is set on the volume (byte 8, bit 0x04 of FinderInfo).
        var info = [UInt8](repeating: 0, count: 32)
        let read = getxattr(model.mountPoint(drive).path, "com.apple.FinderInfo", &info, 32, 0, 0)
        XCTAssertEqual(read, 32)
        XCTAssertEqual(info[8] & 0x04, 0x04)

        // Adding the same bucket twice is refused.
        let twice = await model.addDrive(bucketText: "tester/appbucket", accessKey: "appkey",
                                         secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertEqual(twice, "That bucket is already one of your drives.")

        // Time Machine setup, up to the administrator prompt.
        let key = Keychain.generateRecoveryKey()
        let prepared = await model.prepareBackupDisk(drive, sizeGB: 1, recoveryKey: key)
        let volume = try prepared.get()
        XCTAssertTrue(FileManager.default.fileExists(atPath: volume.path))
        let withBackup = try XCTUnwrap(model.drives.first)
        if let port = withBackup.backup?.sharePort {
            XCTAssertGreaterThanOrEqual(port, Self.firstSharePort, "a test share must not sit on the installed app's port")
        }
        XCTAssertNotNil(withBackup.backup)
        XCTAssertEqual(model.recoveryKey(withBackup), key)
        XCTAssertTrue(model.imageExists(withBackup))
        var payload = [UInt8](repeating: 0, count: 12 * 1_048_576)
        _ = SecRandomCopyBytes(kSecRandomDefault, payload.count, &payload)
        try Data(payload).write(to: volume.appendingPathComponent("backup-payload.bin"))

        // Unmount: the backup disk is ejected and uploads finish first.
        try DiskImage.detach(volume)
        model.backupVolumes[drive.id] = nil
        // By rclone's own records, written with the data: the count in the window is up to some seconds
        // old, and on a busy Mac it still said 0 from before the disk was written (2027-01-02).
        let cache = model.store.paths.cache(for: drive)
        print("after ejecting: the window says \(model.uploads[drive.id]?.pending ?? -1) waiting, the records \(CacheVolume.unsentFiles(in: cache))")
        await wait("uploads", seconds: 120) { CacheVolume.unsentFiles(in: cache) == 0 && model.uploads[drive.id]?.pending == 0 }
        model.remove(withBackup)                                           // forget it on this Mac
        await wait("unmounted") { !DriveEngine.isMountPoint(model.mountPoint(drive).path) }
        XCTAssertNil(model.store.credentials(for: withBackup))
        XCTAssertNil(model.store.recoveryKey(for: withBackup))

        // "Another Mac": nothing local, only the bucket, the keys and the recovery key.
        let other = self.model("second")
        let again = await other.addDrive(bucketText: "tester/appbucket", accessKey: "appkey",
                                         secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(again)
        let restored = try XCTUnwrap(other.drives.first)
        XCTAssertNil(restored.backup)
        await wait("mount on the other Mac") { other.state(restored) == .mounted }
        XCTAssertTrue(other.imageExists(restored))                         // the UI offers Restore

        other.attachBackup(restored, readOnly: true, key: "WRONG-WRONG-WRONG-WRONG-WRONG")
        await wait("wrong key is reported quietly") { other.notes[restored.id] != nil }
        XCTAssertNil(other.backupVolumes[restored.id])
        other.notes[restored.id] = nil

        other.attachBackup(restored, readOnly: true, key: key)
        await wait("backup disk opens", seconds: 90) { other.backupVolumes[restored.id] != nil }
        let opened = try XCTUnwrap(other.backupVolumes[restored.id])
        XCTAssertEqual(try Data(contentsOf: opened.appendingPathComponent("backup-payload.bin")), Data(payload))
        // Read-only: a restore cannot damage the backup.
        XCTAssertThrowsError(try Data("x".utf8).write(to: opened.appendingPathComponent("new.txt")))

        try DiskImage.detach(opened)
        other.backupVolumes[restored.id] = nil
        other.remove(other.drives[0])
        await wait("unmounted") { !DriveEngine.isMountPoint(other.mountPoint(restored).path) }
    }

    /// rclone dies under a backup (killed 2026-12-15 08:36 during Time Machine's copy): the app
    /// starts it again and the drive comes back, but the backup disk on it is gone, its storage
    /// having vanished under it. The app must open the disk again and serve it again, or every
    /// later backup fails with "target volume not mounted" until the app is restarted.
    func testBackupDiskReopensAfterTheMountIsKilled() async throws {
        let model = model("killed")
        let problem = await model.addDrive(bucketText: "tester/killbucket", accessKey: "appkey",
                                           secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(problem)
        let drive = try XCTUnwrap(model.drives.first)
        await wait("mount") { model.state(drive) == .mounted }
        let key = Keychain.generateRecoveryKey()
        let first = try await model.prepareBackupDisk(drive, sizeGB: 1, recoveryKey: key).get()
        let withBackup = try XCTUnwrap(model.drives.first)
        if let port = withBackup.backup?.sharePort {
            XCTAssertGreaterThanOrEqual(port, Self.firstSharePort, "a test share must not sit on the installed app's port")
        }
        let image = try XCTUnwrap(model.store.paths.imageURL(for: withBackup))
        let before = Data("written before the kill".utf8)
        try before.write(to: first.appendingPathComponent("before.txt"))
        sync()

        // A backup keeps writing, which is how the disk finds out its storage is gone. On the
        // 15th rclone took 20 s to come back with 11,000 files in its cache and the disk gave up
        // after 18 s; here it is back in 2 s, so it is killed again until the disk has given up.
        let pattern = "nfsmount HD:killbucket \(model.mountPoint(drive).path)"
        let writer = Task.detached {
            let block = Data(count: 1_048_576)
            while !Task.isCancelled, DriveEngine.isMountPoint(first.path) {
                let fd = open(first.appendingPathComponent("gap.bin").path, O_WRONLY | O_CREAT, 0o644)
                if fd >= 0 {
                    _ = block.withUnsafeBytes { pwrite(fd, $0.baseAddress, block.count, 0) }
                    _ = fsync(fd)
                    close(fd)
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        var kills = 0
        let patience = Date().addingTimeInterval(180)
        while DriveEngine.isMountPoint(first.path) && Date() < patience {
            for line in Shell.run("/usr/bin/pgrep", ["-f", pattern]).output.split(separator: "\n") {
                if let pid = Int32(line), pid > 0, kill(pid, SIGKILL) == 0 { kills += 1 }
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        writer.cancel()
        XCTAssertGreaterThan(kills, 0)
        XCTAssertFalse(DriveEngine.isMountPoint(first.path), "the backup disk outlived its storage for 180 s")
        await wait("remount", seconds: 120) { model.state(drive) == .mounted }

        // The disk is open again, takes writes, and still holds what it held.
        var reopened: URL?
        await wait("the backup disk opens again", seconds: 180) {
            guard let volume = model.backupVolumes[drive.id], DiskImage.attachedVolume(of: image) == volume,
                  (try? Data("after".utf8).write(to: volume.appendingPathComponent("after.txt"))) != nil
            else { return false }
            reopened = volume
            return true
        }
        let volume = try XCTUnwrap(reopened)
        XCTAssertEqual(try Data(contentsOf: volume.appendingPathComponent("before.txt")), before)
        if ShareServer.isInstalled {
            let share = try XCTUnwrap(model.shares[drive.id])
            XCTAssertTrue(share.isRunning)
            XCTAssertEqual(share.folder.path, volume.appendingPathComponent("TimeMachine").path)
            XCTAssertTrue(FileManager.default.fileExists(atPath: share.folder.path))
            XCTAssertTrue(ShareServer.accepts(port: share.port))
        }
    }

    /// A drive that does not answer must not stop the app itself: it has to pause backups when space
    /// runs out, and it looks at the drive every 3 s. On 2027-01-01 from 18:30 it stood still for 9
    /// minutes, its main thread asking the drive whether the backup image's path is a folder.
    /// Here rclone stands still for 40 s, and the main thread must go on all the while.
    func testTheAppGoesOnWhileADriveDoesNotAnswer() async throws {
        let model = model("still")
        let problem = await model.addDrive(bucketText: "tester/stillbucket", accessKey: "appkey",
                                           secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(problem)
        let drive = try XCTUnwrap(model.drives.first)
        await wait("mount") { model.state(drive) == .mounted }
        let found = Shell.run("/usr/bin/pgrep", ["-f", "nfsmount HD:stillbucket \(model.mountPoint(drive).path)"])
        let rclone = try XCTUnwrap(Int32(found.output.trimmingCharacters(in: .whitespacesAndNewlines)))

        XCTAssertEqual(kill(rclone, SIGSTOP), 0)
        DispatchQueue.global().asyncAfter(deadline: .now() + 40) { kill(rclone, SIGCONT) }
        defer { kill(rclone, SIGCONT) }
        let path = model.mountPoint(drive).path + "/asked-while-still"
        let asked = Date()
        let answer = Task.detached { () -> TimeInterval in
            _ = access(path, F_OK)
            return Date().timeIntervalSince(asked)
        }
        var last = Date(), longest: TimeInterval = 0
        while Date().timeIntervalSince(asked) < 38 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            longest = max(longest, Date().timeIntervalSince(last))
            last = Date()
        }
        let waited = await answer.value
        print("the drive answered after \(waited) s; the main thread stood still for at most \(longest) s")
        XCTAssertGreaterThan(waited, 30, "the drive answered, so this proves nothing")
        XCTAssertLessThan(longest, 3, "the app stood still with the drive")
    }

    /// Quitting closes everything first, which can take a minute. The window must go on meanwhile and
    /// say so: on 2027-01-01 it stood still for that minute and looked frozen.
    func testQuittingDoesNotFreezeTheWindow() async throws {
        let model = model("quit")
        let problem = await model.addDrive(bucketText: "tester/quitbucket", accessKey: "appkey",
                                           secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(problem)
        let drive = try XCTUnwrap(model.drives.first)
        await wait("mount") { model.state(drive) == .mounted }
        let found = Shell.run("/usr/bin/pgrep", ["-f", "nfsmount HD:quitbucket \(model.mountPoint(drive).path)"])
        let rclone = try XCTUnwrap(Int32(found.output.trimmingCharacters(in: .whitespacesAndNewlines)))
        XCTAssertEqual(kill(rclone, SIGSTOP), 0)              // a drive that takes its time to close
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) { kill(rclone, SIGCONT) }
        defer { kill(rclone, SIGCONT) }

        let began = Date()
        var done = false
        Task { await model.takeDown(); done = true }
        var last = Date(), longest: TimeInterval = 0
        while !done, Date().timeIntervalSince(began) < 120 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            longest = max(longest, Date().timeIntervalSince(last))
            last = Date()
            if !done { XCTAssertTrue(model.quitting) }
        }
        let took = Date().timeIntervalSince(began)
        print("closing took \(took) s; the main thread stood still for at most \(longest) s")
        XCTAssertTrue(done)
        XCTAssertGreaterThan(took, 3, "it closed at once, so this proves nothing")
        XCTAssertLessThan(longest, 2, "the window stood still while the drive closed")
        XCTAssertFalse(DriveEngine.isMountPoint(model.mountPoint(drive).path))
    }

    /// Several Macs back up to one bucket, each to its own folder. A drive that would overlap one
    /// already on this Mac is refused; another Mac's folder does not show this Mac's backup disk.
    func testFolderDrivesShareABucketWithoutOverlapping() async throws {
        let keys = (access: "appkey", secret: "appsecret12345")
        let alice = model("lab-alice")
        let added = await alice.addDrive(bucketText: "tester/labbucket/macs/alice", accessKey: keys.access,
                                         secretKey: keys.secret, cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(added)
        let drive = try XCTUnwrap(alice.drives.first)
        XCTAssertEqual(drive.name, "alice")
        XCTAssertEqual(drive.folder, "macs/alice")
        XCTAssertEqual(drive.location, "tester/labbucket/macs/alice")
        await wait("mount") { alice.state(drive) == .mounted }

        // The same folder, the bucket around it, and a folder inside it are all refused.
        let twice = await alice.addDrive(bucketText: "tester/labbucket/macs/alice", accessKey: keys.access,
                                         secretKey: keys.secret, cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertEqual(twice, "That folder is already one of your drives.")
        let around = await alice.addDrive(bucketText: "tester/labbucket", accessKey: keys.access,
                                          secretKey: keys.secret, cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertEqual(around?.contains("tester/labbucket holds the drive “alice” (tester/labbucket/macs/alice)"), true, around ?? "")
        let inside = await alice.addDrive(bucketText: "tester/labbucket/macs/alice/photos", accessKey: keys.access,
                                          secretKey: keys.secret, cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertEqual(inside?.contains("is inside the drive “alice” (tester/labbucket/macs/alice)"), true, inside ?? "")
        XCTAssertEqual(alice.drives.map(\.id), [drive.id])
        XCTAssertEqual(alice.store.load().map(\.id), [drive.id])

        // This Mac's backup disk goes into its folder.
        let key = Keychain.generateRecoveryKey()
        let volume = try await alice.prepareBackupDisk(drive, sizeGB: 1, recoveryKey: key).get()
        try DiskImage.detach(volume)
        alice.backupVolumes[drive.id] = nil
        await wait("uploads", seconds: 120) { alice.uploads[drive.id]?.pending == 0 }
        let bands = Self.work.appendingPathComponent("store/labbucket/macs/alice/TimeMachine.sparsebundle/bands")
        XCTAssertTrue(FileManager.default.fileExists(atPath: bands.path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: Self.work.appendingPathComponent("store/labbucket/TimeMachine.sparsebundle").path))

        // Another Mac, its own folder in the same bucket: a folder that does not exist yet is
        // added and mounted, and it holds no backup disk, so it is offered a new one.
        let bob = model("lab-bob")
        let bobAdded = await bob.addDrive(bucketText: "tester/labbucket/macs/bob", accessKey: keys.access,
                                          secretKey: keys.secret, cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(bobAdded)
        let bobs = try XCTUnwrap(bob.drives.first)
        XCTAssertEqual(bobs.name, "bob")
        await wait("bob's mount") { bob.state(bobs) == .mounted }
        XCTAssertFalse(bob.imageExists(bobs))

        // The same Mac's folder, added elsewhere, does show its disk (to restore from).
        let restorer = model("lab-restore")
        let restoreAdded = await restorer.addDrive(bucketText: "tester/labbucket/macs/alice", accessKey: keys.access,
                                                   secretKey: keys.secret, cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(restoreAdded)
        let restored = try XCTUnwrap(restorer.drives.first)
        await wait("restore mount") { restorer.state(restored) == .mounted }
        XCTAssertTrue(restorer.imageExists(restored))
    }

    /// The move waits for what is not uploaded yet, and says so when that takes too long.
    @MainActor
    func testCacheMoveWaitsForUploads() async throws {
        try XCTSkipIf(TimeMachine.progress().running, "a Time Machine backup is running")
        let model = model("move")
        let problem = await model.addDrive(bucketText: "tester/movebucket", accessKey: "appkey",
                                           secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(problem)
        let drive = try XCTUnwrap(model.drives.first)
        await wait("mount") { model.state(drive) == .mounted }
        let file = model.mountPoint(drive).appendingPathComponent("waits.bin", isDirectory: false)
        try await Task.detached { try Data(count: 5_000_000).write(to: file) }.value
        await wait("the file to be seen waiting") { (model.uploads[drive.id]?.pending ?? 0) > 0 }
        let early = await model.waitToMoveCache(seconds: 0) { 500_000_000_000 }
        XCTAssertTrue(early?.contains("not been uploaded") == true, early ?? "nothing in the way")
        let late = await model.waitToMoveCache(seconds: 60) { 500_000_000_000 }
        XCTAssertNil(late)
        let stored = Self.work.appendingPathComponent("store/movebucket/waits.bin").path
        XCTAssertTrue(FileManager.default.fileExists(atPath: stored))
        // Room for the margin but not for the 5 MB cached as well: uploaded files leave the cache,
        // so a nearly full disk does not hold up the move (2027-01-02: 13 GB cached, 13 GB free).
        let tight = await model.waitToMoveCache(seconds: 150) { 10_002_000_000 }
        XCTAssertNil(tight)
        XCTAssertLessThan(model.uploads[drive.id]?.cacheBytes ?? .max, 2_000_001)
        let again = try await Task.detached { try Data(contentsOf: file) }.value
        XCTAssertEqual(again, Data(count: 5_000_000), "it is still on the drive")
        let full = await model.waitToMoveCache(seconds: 0) { 9_000_000_000 }
        XCTAssertTrue(full?.contains("free on this Mac") == true, full ?? "nothing in the way")
    }

    /// Closing the backup disk writes to the drive once more. On 2027-01-02 the drive was stopped 3 s
    /// later, 5 files had not been uploaded, and the cache could not move.
    func testClosingForTheCacheMoveLeavesNothingToUpload() async throws {
        let model = model("closing")
        let problem = await model.addDrive(bucketText: "tester/closingbucket", accessKey: "appkey",
                                           secretKey: "appsecret12345", cacheLimitGB: 1, mountAtLogin: false)
        XCTAssertNil(problem)
        let drive = try XCTUnwrap(model.drives.first)
        await wait("mount") { model.state(drive) == .mounted }
        let volume = try await model.prepareBackupDisk(drive, sizeGB: 1, recoveryKey: Keychain.generateRecoveryKey()).get()
        try Data("in the backup".utf8).write(to: volume.appendingPathComponent("kept.txt"))
        sync()
        let blocked = await model.waitToMoveCache(seconds: 120) { 500_000_000_000 }
        XCTAssertNil(blocked)
        try Data("just before the disk closes".utf8).write(to: volume.appendingPathComponent("last.txt"))

        let parts = model.takeOpen(), cache = model.store.paths.homeCache(for: drive)
        let log = Self.work.appendingPathComponent("closing.log")
        try await Task.detached { try AppModel.closeForMove(parts, log: log) }.value
        XCTAssertFalse(DriveEngine.isMountPoint(model.mountPoint(drive).path))
        XCTAssertGreaterThan(CacheVolume.lengths(in: cache).count, 0)
        XCTAssertEqual(CacheVolume.unsentFiles(in: cache), 0)
    }

    @MainActor
    func testCacheMovesOnlyWhenNothingCanBeLostAndBothCopiesFit() {
        let gb: Int64 = 1_000_000_000
        let problem = { (running: Bool, pending: Int, free: Int64) in
            AppModel.cacheMoveProblem(backupRunning: running, pending: pending, cachedBytes: 40 * gb, freeBytes: free) }
        XCTAssertNil(problem(false, 0, 50 * gb))
        XCTAssertTrue(problem(true, 0, 500 * gb)?.contains("backup is running") == true)
        XCTAssertTrue(problem(false, 1, 500 * gb)?.contains("not been uploaded") == true)
        XCTAssertTrue(problem(false, 0, 49 * gb)?.contains("50 GB") == true)
        // 2027-01-01: 13 GB cached and 27 GB free, where the cache shrinks no further by itself.
        XCTAssertNil(AppModel.cacheMoveProblem(backupRunning: false, pending: 0, cachedBytes: 13_400_000_000, freeBytes: 27 * gb))
    }
}
