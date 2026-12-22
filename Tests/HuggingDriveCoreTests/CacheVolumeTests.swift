import XCTest
@testable import HuggingDriveCore

/// The cache on a volume of its own, for real: a real APFS container (in a disk image, so no
/// administrator is needed), a real encrypted volume in it, the real keychain, and a real drive.
/// Not covered: the administrator prompt and Time Machine's exclusion, which need a person.
final class CacheVolumeTests: XCTestCase {
    static let port = 18447
    static let credentials = Credentials(accessKey: "testkey", secretKey: "testsecret12345")
    var work: URL!
    var server: Process!
    var keychain: Keychain!
    var image: URL!
    var disks: [String] = []
    var paths: DrivePaths!

    override func setUpWithError() throws {
        work = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hd-cache-volume-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: work.appendingPathComponent("store/testbucket"), withIntermediateDirectories: true)
        keychain = Keychain(service: "com.contextlab.hugging-drive.tests.\(UUID().uuidString.prefix(8))")
        paths = DrivePaths(root: work.appendingPathComponent("support"), caches: work.appendingPathComponent("caches"),
                           logs: work.appendingPathComponent("logs"), mounts: work.appendingPathComponent("mounts"))
        server = Process()
        server.executableURL = URL(fileURLWithPath: try XCTUnwrap(Shell.rclone))
        server.arguments = ["serve", "s3", "--addr", "127.0.0.1:\(Self.port)",
                            "--auth-key", "\(Self.credentials.accessKey),\(Self.credentials.secretKey)",
                            work.appendingPathComponent("store").path]
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        try server.run()
        image = work.appendingPathComponent("disk.sparseimage")
        let made = Shell.run("/usr/bin/hdiutil", ["create", "-size", "3g", "-type", "SPARSE", "-fs", "APFS", "-volname", "HDHome", image.path])
        XCTAssertTrue(made.succeeded, made.error)
    }

    override func tearDown() {
        detach()
        keychain.delete(CacheVolume.keychainAccount)
        server.terminate()
        server.waitUntilExit()
        try? FileManager.default.removeItem(at: work)
    }

    /// Attach the disk image and return its APFS container, such as "disk9".
    func attach() throws -> String {
        let result = Shell.run("/usr/bin/hdiutil", ["attach", "-nomount", "-nobrowse", "-plist", image.path])
        XCTAssertTrue(result.succeeded, result.error)
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(result.output.utf8), format: nil) as? [String: Any])
        disks = try XCTUnwrap(plist["system-entities"] as? [[String: Any]]).compactMap { $0["dev-entry"] as? String }
        let container = try XCTUnwrap(disks.compactMap { CacheVolume.info($0)?["APFSContainerReference"] as? String }.first)
        XCTAssertNotEqual(container, CacheVolume.container(of: FileManager.default.homeDirectoryForCurrentUser), "never this Mac's own disk")
        return container
    }

    func detach() {
        guard let first = disks.min(by: { $0.count == $1.count ? $0 < $1 : $0.count < $1.count }) else { return }
        Shell.run("/usr/bin/hdiutil", ["detach", "-force", first])
        disks = []
    }

    func make(in container: String, reserve: Int64? = 500_000_000) throws -> CacheVolume {
        try CacheVolume.make(container: container, root: paths.root, keychain: keychain, reserveBytes: reserve, exclude: false) {
            Shell.run("/bin/sh", ["-c", $0]).output
        }
    }

    func drive() -> Drive {
        Drive(name: "volumedrive", namespace: "tester", bucket: "testbucket", cacheLimitGB: 1, endpoint: "http://127.0.0.1:\(Self.port)")
    }

    func engine(_ drive: Drive) throws -> DriveEngine {
        let engine = try DriveEngine(drive: drive, credentials: Self.credentials, paths: paths, keychain: keychain)
        engine.writeBackSeconds = 1
        return engine
    }

    func wait(_ what: String, seconds: TimeInterval = 90, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() && Date() < deadline { usleep(200_000) }
        XCTAssertTrue(condition(), "timed out waiting for: \(what)")
    }

    func testVolumeIsEncryptedReservedAndOpensAgainAfterItWasLocked() throws {
        let volume = try make(in: try attach())
        XCTAssertTrue(volume.isMounted(root: paths.root))
        let info = try XCTUnwrap(CacheVolume.info(volume.uuid))
        XCTAssertEqual(info["FileVault"] as? Bool, true, "\(info)")
        let place = CacheVolume.mountPoint(root: paths.root)
        try Data("kept".utf8).write(to: place.appendingPathComponent("a.txt"))
        let listing = Shell.run("/usr/sbin/diskutil", ["apfs", "list", "-plist"]).output
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(listing.utf8), format: nil) as? [String: Any])
        let volumes = (plist["Containers"] as? [[String: Any]] ?? []).flatMap { $0["Volumes"] as? [[String: Any]] ?? [] }
        let mine = try XCTUnwrap(volumes.first { $0["APFSVolumeUUID"] as? String == volume.uuid })
        XCTAssertGreaterThanOrEqual((mine["CapacityReserve"] as? NSNumber)?.int64Value ?? 0, 500_000_000)

        // As after a restart of the Mac: the volume is there, locked and not mounted.
        detach()
        XCTAssertFalse(volume.isMounted(root: paths.root))
        _ = try attach()
        XCTAssertEqual(CacheVolume.info(volume.uuid)?["Locked"] as? Bool, true)
        XCTAssertTrue(volume.ensureMounted(root: paths.root, keychain: keychain))
        XCTAssertEqual(try String(contentsOf: place.appendingPathComponent("a.txt"), encoding: .utf8), "kept")
        XCTAssertEqual(try make(in: "none"), volume, "a setup that was cut short goes on with the same volume")
    }

    func testReserveLeavesRoomOnTheMac() {
        let gb: Int64 = 1_000_000_000
        XCTAssertEqual(CacheVolume.reserveBytes(cacheLimitsGB: [50], freeBytes: 200 * gb), 50 * gb)
        XCTAssertEqual(CacheVolume.reserveBytes(cacheLimitsGB: [50, 20], freeBytes: 200 * gb), 70 * gb)
        XCTAssertEqual(CacheVolume.reserveBytes(cacheLimitsGB: [50], freeBytes: 60 * gb), 35 * gb)
        XCTAssertNil(CacheVolume.reserveBytes(cacheLimitsGB: [50], freeBytes: 30 * gb))
    }

    func testDriveMovesToTheVolumeAndWaitsWhenTheVolumeIsGone() throws {
        let drive = drive(), first = try engine(drive)
        first.start()
        wait("the drive") { first.state == .mounted }
        let data = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try data.write(to: first.mountPoint.appendingPathComponent("one.bin"))
        wait("the upload") { first.uploadStatus()?.pending == 0 && FileManager.default.fileExists(atPath: self.work.appendingPathComponent("store/testbucket/one.bin").path) }
        first.stop()

        let old = paths.homeCache(for: drive)
        // A cache file with a hole, as rclone leaves when only part of a file was read.
        let holed = old.appendingPathComponent("vfs/holed.bin")
        let handle = open(holed.path, O_RDWR | O_CREAT, 0o600)
        XCTAssertEqual(ftruncate(handle, 200_000_000), 0)
        XCTAssertEqual(pwrite(handle, "end", 3, 199_999_000), 3)
        close(handle)
        let volume = try make(in: try attach())
        try volume.take([drive], paths: paths)
        let new = paths.cache(for: drive)
        XCTAssertTrue(new.path.hasPrefix(CacheVolume.mountPoint(root: paths.root).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertLessThan(DiskGuard.bytesOnDisk(in: new), 50_000_000, "the hole was filled")
        try FileManager.default.removeItem(at: new.appendingPathComponent("vfs/holed.bin"))

        let second = try engine(drive)
        second.start()
        wait("the drive, on the volume") { second.state == .mounted }
        XCTAssertEqual(try Data(contentsOf: second.mountPoint.appendingPathComponent("one.bin")), data)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path), "nothing is cached in the old place")
        second.stop()

        detach()
        let third = try engine(drive)
        third.start()
        wait("the drive to wait") { third.state == .waitingForCache }
        XCTAssertFalse(third.isMounted)
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.path), "nothing is written where the volume would be")
        _ = try attach()
        wait("the drive to come back with its volume", seconds: 180) { third.state == .mounted }
        third.stop()
    }

    func testCacheWithFilesNotUploadedStaysWhereItIs() throws {
        let drive = drive(), old = paths.homeCache(for: drive)
        let records = old.appendingPathComponent("vfsMeta/bucket")
        try FileManager.default.createDirectory(at: records, withIntermediateDirectories: true)
        try Data(#"{"Size":1,"Dirty":false}"#.utf8).write(to: records.appendingPathComponent("sent"))
        try Data(#"{"Size":1,"Dirty":true}"#.utf8).write(to: records.appendingPathComponent("waiting"))
        try Data("not a record".utf8).write(to: records.appendingPathComponent("unreadable"))
        XCTAssertEqual(CacheVolume.unsentFiles(in: old), 2)
        let volume = try make(in: try attach())
        XCTAssertThrowsError(try volume.take([drive], paths: paths))
        XCTAssertFalse(CacheVolume.inUse(root: paths.root))
        XCTAssertEqual(paths.cache(for: drive), old)
        XCTAssertTrue(FileManager.default.fileExists(atPath: records.appendingPathComponent("waiting").path))
    }
}
