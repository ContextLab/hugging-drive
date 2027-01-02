import Foundation

/// A volume of its own for the drives' caches, inside this Mac's disk.
///
/// Time Machine takes a snapshot of the home volume for each backup, and a snapshot keeps every
/// file that is deleted after it. A backup turns the whole cache over many times, so each snapshot
/// held up to one cache: on 2026-12-22, 21.8 GB of evicted cache files in 93 minutes, about 70% of
/// what the disk lost. Snapshots are per volume, so a cache outside the home volume, on a volume
/// Time Machine leaves out, gives its space back at once. The volume also has a reserve, which
/// other programs cannot use up.
///
/// It is encrypted: the home volume may be protected by FileVault, and a new volume is not. The
/// passphrase is random and in the login keychain, like the drives' other secrets.
public struct CacheVolume: Codable, Equatable {
    public let uuid: String

    public init(uuid: String) { self.uuid = uuid }

    static let name = "Hugging Drive Cache"
    static let keychainAccount = "cache-volume"
    private static let diskutil = "/usr/sbin/diskutil"

    // MARK: Which volume is in use

    /// Written once the caches are on the volume; from then on the drives use it.
    static func recordFile(root: URL) -> URL { root.appendingPathComponent("cache-volume.json") }
    /// Written when the volume has been made and its caches have not all been moved yet, so a
    /// setup that was cut short goes on with the same volume.
    static func pendingFile(root: URL) -> URL { root.appendingPathComponent("cache-volume-new.json") }
    public static func mountPoint(root: URL) -> URL { root.appendingPathComponent("CacheVolume", isDirectory: true) }

    /// Whether the drives' caches are on the volume. Asks only for the record's existence: one
    /// that cannot be read must not send a drive back to the old place, where the files still
    /// waiting to upload are not.
    public static func inUse(root: URL) -> Bool { FileManager.default.fileExists(atPath: recordFile(root: root).path) }

    /// Whether the volume has been made and the caches have yet to move to it: that needs no
    /// administrator any more, so the app goes on with it by itself.
    public static func begun(root: URL) -> Bool {
        guard !inUse(root: root), let volume = read(pendingFile(root: root)) else { return false }
        return info(volume.uuid) != nil
    }

    static func read(_ file: URL) -> CacheVolume? {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(CacheVolume.self, from: $0) }
    }

    func write(to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }

    // MARK: Making it

    /// The APFS container (such as "disk3") that holds `url`. diskutil knows only disks and mount
    /// points, not folders, so it is asked about the disk the folder is on.
    public static func container(of url: URL) -> String? {
        var place = statfs()
        guard statfs(url.path, &place) == 0 else { return nil }
        let device = withUnsafePointer(to: &place.f_mntfromname) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return info(device)?["APFSContainerReference"] as? String
    }

    static func info(_ device: String) -> [String: Any]? {
        let result = Shell.run(diskutil, ["info", "-plist", device], timeout: 60)
        guard result.succeeded else { return nil }
        return try? PropertyListSerialization.propertyList(from: Data(result.output.utf8), format: nil) as? [String: Any]
    }

    /// How much to reserve: the smallest cache each drive works with, and no more. What is reserved
    /// is lost to the rest of the Mac even while the cache is smaller, so a cache that gives up
    /// files for a full disk would give nothing back. nil when reserving it would leave this Mac
    /// under what a paused backup waits for: then the volume is made without a reserve.
    public static func reserveBytes(cacheLimitsGB: [Int], freeBytes: Int64) -> Int64? {
        let wanted = Int64(cacheLimitsGB.reduce(0) { $0 + min($1, DiskGuard.cacheFloorGB) }) * 1_000_000_000
        return wanted > 0 && freeBytes - wanted >= DiskGuard.resumeFreeBytes ? wanted : nil
    }

    /// Make the volume in `container` and mount it at its place under `root`; a volume left by a
    /// setup that was cut short is used again. `run` runs a shell script and returns what it
    /// printed: as administrator when not given; directly in tests, whose container is a disk image
    /// the user owns. `exclude` keeps Time Machine off the volume, which needs an administrator.
    public static func make(container: String, root: URL, keychain: Keychain, reserveBytes: Int64?,
                            exclude: Bool = true,
                            run: ((String) throws -> String)? = nil) throws -> CacheVolume {
        if let begun = read(pendingFile(root: root)), info(begun.uuid) != nil {
            guard begun.ensureMounted(root: root, keychain: keychain) else { throw DriveError.command("The cache volume could not be opened.") }
            return begun
        }
        let manager = FileManager.default, place = mountPoint(root: root)
        try manager.createDirectory(at: place, withIntermediateDirectories: true)
        // In the keychain before the volume exists, so no volume can be left that nothing opens.
        let passphrase = Keychain.generateRecoveryKey()
        try keychain.set(passphrase, for: keychainAccount)

        let folder = manager.temporaryDirectory.appendingPathComponent("hd-\(UUID().uuidString)")
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: folder) }
        let secret = folder.appendingPathComponent("p")
        manager.createFile(atPath: secret.path, contents: Data(passphrase.utf8), attributes: [.posixPermissions: 0o600])
        let quoted = TimeMachine.quoted
        // Only a volume this script has just made is ever deleted, by the identifier it was given.
        let text = """
        #!/bin/sh
        OUT=$(\(diskutil) apfs addVolume \(quoted(container)) APFS \(quoted(name)) -stdinpassphrase \\
          \(reserveBytes.map { "-reserve \($0)b" } ?? "") -nomount < \(quoted(secret.path)) 2>&1)
        VOLUME=$(printf '%s\\n' "$OUT" | /usr/bin/sed -n 's/.*Created new APFS Volume \\(disk[0-9]*s[0-9]*\\).*/\\1/p' | /usr/bin/head -1)
        if [ -z "$VOLUME" ]; then /bin/rm -f \(quoted(secret.path)); printf '%s\\n' "$OUT"; echo "HD-MAKE-FAILED"; exit 0; fi
        undo() { cd /; \(diskutil) apfs deleteVolume "$VOLUME" >/dev/null 2>&1; echo "$1"; exit 0; }
        # Made without mounting it, as macOS takes a mount place there only from root. It is then locked.
        \(diskutil) apfs unlockVolume "$VOLUME" -stdinpassphrase -nomount < \(quoted(secret.path)) >/dev/null 2>&1
        /bin/rm -f \(quoted(secret.path))
        \(diskutil) mount nobrowse -mountPoint \(quoted(place.path)) "$VOLUME" >/dev/null 2>&1 || undo HD-MAKE-FAILED
        # Root changes the owner of the new volume's own top folder and of nothing else: its place is
        # in the user's folder, where a link could have been put, so look at what was entered.
        cd \(quoted(place.path)) && [ "$(/bin/df -P . | /usr/bin/awk 'NR==2 {print $1}')" = "/dev/$VOLUME" ] || undo HD-MAKE-FAILED
        /usr/sbin/chown \(getuid()):\(getgid()) . && /bin/chmod 700 . || undo HD-MAKE-FAILED
        cd /
        \(exclude ? "/usr/bin/tmutil addexclusion -v \(quoted(place.path)) 2>&1 || undo HD-EXCLUDE-FAILED" : ":")
        echo "HD-VOLUME $VOLUME"
        """
        // Handed over as text, not as a file another program could change while macOS asks for the
        // password; it holds the passphrase's file name, not the passphrase.
        let output = try run?(text) ?? TimeMachine.runAsAdministrator("/bin/sh", ["-c", text])
        if output.contains("Full Disk Access") { throw DriveError.command(TimeMachine.needsFullDiskAccess) }
        if output.contains("HD-EXCLUDE-FAILED") { throw DriveError.command("Time Machine would not leave out the cache volume, so it was not made.") }
        guard let line = output.split(separator: "\n").first(where: { $0.hasPrefix("HD-VOLUME ") }),
              let uuid = info(String(line.dropFirst("HD-VOLUME ".count)))?["VolumeUUID"] as? String else {
            throw DriveError.command(output.isEmpty ? "The cache volume was not made." : "macOS did not make the cache volume: \(output.split(separator: "\n").joined(separator: " "))")
        }
        let volume = CacheVolume(uuid: uuid)
        try volume.write(to: pendingFile(root: root))
        guard volume.ensureMounted(root: root, keychain: keychain) else { throw DriveError.command("The cache volume could not be opened.") }
        return volume
    }

    // MARK: Opening it

    /// Whether this volume, and not another or an empty folder, is at its place.
    func isMounted(root: URL) -> Bool {
        let place = Self.mountPoint(root: root)
        guard DriveEngine.isMountPoint(place.path) else { return false }
        let values = try? URL(fileURLWithPath: place.path).resourceValues(forKeys: [.volumeUUIDStringKey])
        return values?.volumeUUIDString?.uppercased() == uuid.uppercased()
    }

    /// Unlock and mount the volume at its place, out of Finder's sight. False when it cannot be:
    /// the caller must then wait, and never use the folder it would be mounted on.
    @discardableResult
    public func ensureMounted(root: URL, keychain: Keychain) -> Bool {
        if isMounted(root: root) { return true }
        guard let now = Self.info(uuid) else { return false }
        if now["Locked"] as? Bool == true {
            guard let passphrase = keychain.get(Self.keychainAccount) else { return false }
            Shell.run(Self.diskutil, ["apfs", "unlockVolume", uuid, "-stdinpassphrase", "-nomount"], input: passphrase, timeout: 90)
        } else if let elsewhere = now["MountPoint"] as? String, !elsewhere.isEmpty {
            Shell.run(Self.diskutil, ["unmount", uuid], timeout: 90)      // macOS mounted it in /Volumes
        }
        let place = Self.mountPoint(root: root)
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        Shell.run(Self.diskutil, ["mount", "nobrowse", "-mountPoint", place.path, uuid], timeout: 90)
        return isMounted(root: root)
    }

    /// For a drive about to start: true when its cache can be used, wherever it is.
    static func ready(root: URL, keychain: Keychain) -> Bool {
        guard inUse(root: root) else { return true }
        return read(recordFile(root: root))?.ensureMounted(root: root, keychain: keychain) ?? false
    }

    // MARK: Moving the caches

    /// Files in a drive's cache that have not reached the bucket, by rclone's own records. A
    /// record that cannot be read counts: it may be one.
    static func unsentFiles(in cache: URL) -> Int {
        struct Record: Decodable { let Dirty: Bool }
        let records = cache.appendingPathComponent("vfsMeta", isDirectory: true)
        guard FileManager.default.fileExists(atPath: records.path) else { return 0 }
        var count = 0
        let complete = FileWalk.files(in: records) { name, _ in
            let record = (try? Data(contentsOf: records.appendingPathComponent(name, isDirectory: false)))
                .flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
            if record?.Dirty ?? true { count += 1 }
        }
        if !complete { count += 1 }                       // a folder that cannot be read may hold one
        return count
    }

    /// Every regular file under `folder`, by path from there, with its length.
    static func lengths(in folder: URL) -> [String: Int] {
        var all: [String: Int] = [:]
        FileWalk.files(in: folder) { all[$0] = Int($1.st_size) }
        return all
    }

    /// What a mounted drive's NFS handles stand for, one entry for every path it has shown. A drive
    /// starts a new mount, which asks for new ones, so these (883,045 on 2027-01-02) stay behind.
    private static let handles = "serve-nfs-handle-cache-disk"

    /// Copy one drive's cache to the volume, holes and all: rclone's files are sparse, and a copy
    /// that filled the holes could be far larger. The drive must be stopped and everything
    /// uploaded. The old copy stays; see `finish`.
    static func copyCache(from old: URL, to new: URL) throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: old.path) else { return }
        let waiting = unsentFiles(in: old)
        guard waiting == 0 else { throw DriveError.command("\(waiting) files have not been uploaded yet. Move the cache once they are.") }
        let part = new.appendingPathExtension("part")
        for left in [part, new] where manager.fileExists(atPath: left.path) { try manager.removeItem(at: left) }
        let sparse = copyfile_flags_t(1 << 27)                    // COPYFILE_DATA_SPARSE
        try manager.createDirectory(at: part, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for name in try manager.contentsOfDirectory(atPath: old.path) where name != handles {
            guard copyfile(old.appendingPathComponent(name).path, part.appendingPathComponent(name).path, nil,
                           copyfile_flags_t(COPYFILE_ALL | COPYFILE_RECURSIVE) | sparse) == 0 else {
                let reason = String(cString: strerror(errno))
                try? manager.removeItem(at: part)
                throw DriveError.command("The cache could not be copied to its volume: \(reason).")
            }
        }
        let copied = lengths(in: part), wanted = lengths(in: old).filter { !$0.key.hasPrefix(handles + "/") }
        guard copied == wanted else {
            try? manager.removeItem(at: part)
            let wrong = Set(wanted.keys).union(copied.keys).filter { wanted[$0] != copied[$0] }.sorted()
            throw DriveError.command("The copy of the cache on its volume is not complete: \(wrong.count) of \(wanted.count) files differ, such as \(wrong.first ?? "").")
        }
        try manager.moveItem(at: part, to: new)
    }

    /// Move the caches of `drives`, all stopped, to this volume and use it from now on. Nothing
    /// changes for the drives until every copy is there; the old copies go last.
    public func take(_ drives: [Drive], paths: DrivePaths) throws {
        guard isMounted(root: paths.root) else { throw DriveError.command("The cache volume is not open.") }
        let place = Self.mountPoint(root: paths.root)
        for drive in drives { try Self.copyCache(from: paths.homeCache(for: drive), to: place.appendingPathComponent(drive.id)) }
        try write(to: Self.recordFile(root: paths.root))
        try? FileManager.default.removeItem(at: Self.pendingFile(root: paths.root))
        for drive in drives { try? FileManager.default.removeItem(at: paths.homeCache(for: drive)) }
    }
}
