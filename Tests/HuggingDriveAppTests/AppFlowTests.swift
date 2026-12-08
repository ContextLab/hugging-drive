import XCTest
import CryptoKit
import WebKit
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
        try! FileManager.default.createDirectory(at: work.appendingPathComponent("store/appbucket"),
                                                 withIntermediateDirectories: true)
        server.executableURL = URL(fileURLWithPath: Shell.find("rclone")!)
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

    func model(_ name: String) -> AppModel {
        let model = AppModel(store: store(name), endpoint: "http://127.0.0.1:\(Self.port)",
                             loginItem: LoginItem(directory: Self.work.appendingPathComponent("agents-\(name)")))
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

    /// The key finder runs in a real web view. The page here is our own stand-in: Hugging
    /// Face's signed-in page cannot be loaded in a test, so its real layout is not covered.
    func testKeyFinderWaitsForBothKeys() async throws {
        let view = WKWebView(frame: .zero)
        func find(in html: String) async throws -> (String, String)? {
            view.loadHTMLString(html, baseURL: nil)
            for _ in 0..<50 {
                try await Task.sleep(nanoseconds: 100_000_000)
                if (try? await view.evaluateJavaScript("document.readyState") as? String) == "complete" { break }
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
        XCTAssertNotNil(withBackup.backup)
        XCTAssertEqual(model.recoveryKey(withBackup), key)
        XCTAssertTrue(model.imageExists(withBackup))
        var payload = [UInt8](repeating: 0, count: 12 * 1_048_576)
        _ = SecRandomCopyBytes(kSecRandomDefault, payload.count, &payload)
        try Data(payload).write(to: volume.appendingPathComponent("backup-payload.bin"))

        // Unmount: the backup disk is ejected and uploads finish first.
        try DiskImage.detach(volume)
        model.backupVolumes[drive.id] = nil
        await wait("uploads", seconds: 120) { model.uploads[drive.id]?.pending == 0 }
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
}
