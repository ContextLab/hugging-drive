import XCTest
import CryptoKit
@testable import HuggingDriveCore

/// Everything here is real: the login keychain, a real S3 server (rclone's own, on
/// localhost), a real rclone mount, and real encrypted disk images made by macOS.
final class CoreTests: XCTestCase {
    static var work: URL!
    static var server: Process!
    static let port = 18441
    static let credentials = Credentials(accessKey: "testkey", secretKey: "testsecret12345")

    override class func setUp() {
        work = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("hugging-drive-tests-\(UUID().uuidString.prefix(8))")
        try! FileManager.default.createDirectory(at: work.appendingPathComponent("store/testbucket"),
                                                 withIntermediateDirectories: true)
        server = Process()
        server.executableURL = URL(fileURLWithPath: Shell.find("rclone")!)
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
        for bad in ["alice", "alice/", "/b", "a/b/c", "a b/c", ""] {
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
        XCTAssertTrue(DiskGuard.shouldPauseBackup(freeBytes: 1_000_000_000, pendingUploads: 12))
        XCTAssertFalse(DiskGuard.shouldPauseBackup(freeBytes: 1_000_000_000, pendingUploads: 0))
        XCTAssertFalse(DiskGuard.shouldPauseBackup(freeBytes: 80_000_000_000, pendingUploads: 500))
        XCTAssertGreaterThan(DiskGuard.freeBytes(at: Self.work), 0)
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

    func testMountLeftByAForceQuitAppIsReplaced() throws {
        // First engine mounts; then it is abandoned without stop(), as when the app is force-quit.
        let first = try engine("orphan")
        first.start()
        wait("mount") { first.state == .mounted }
        let mountPoint = first.mountPoint.path
        let orphans = DriveEngine.mountProcesses(bucket: "testbucket", mountPoint: mountPoint)
        XCTAssertEqual(orphans.count, 1)
        first.abandonForTesting()

        let second = try engine("orphan")
        second.start()
        wait("second mount") { second.state == .mounted }
        let now = DriveEngine.mountProcesses(bucket: "testbucket", mountPoint: mountPoint)
        XCTAssertEqual(now.count, 1)
        XCTAssertNotEqual(now, orphans)                    // the old rclone is gone, a new one serves
        try Data("after".utf8).write(to: second.mountPoint.appendingPathComponent("orphan.txt"))
        wait("upload") { FileManager.default.fileExists(atPath: self.store.appendingPathComponent("orphan.txt").path) }
        second.stop()
        XCTAssertEqual(DriveEngine.mountProcesses(bucket: "testbucket", mountPoint: mountPoint).count, 0)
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
        XCTAssertEqual(TimeMachine.addDestinationCommand(volume: URL(fileURLWithPath: "/Volumes/Jeremy's Backup")),
                       "/usr/bin/tmutil setdestination -a '/Volumes/Jeremy'\\''s Backup'")
    }
}
