import Foundation
import Security

/// The encrypted disk image that Time Machine backs up to. It is a "sparse bundle":
/// a folder of 8 MB pieces, so a backup only uploads the pieces that changed.
public enum DiskImage {
    private static let hdiutil = "/usr/bin/hdiutil"

    /// Create a new encrypted image at `url` that can grow to `sizeGB`. Case-sensitive APFS
    /// is the format Time Machine itself uses for backup disks.
    public static func create(at url: URL, sizeGB: Int, volumeName: String, password: String) throws {
        let result = Shell.run(hdiutil, [
            "create", "-size", "\(sizeGB)g", "-type", "SPARSEBUNDLE", "-fs", "Case-sensitive APFS",
            "-volname", volumeName, "-encryption", "AES-256", "-stdinpass", url.path,
        ], input: password)
        guard result.succeeded else { throw DriveError.command("Could not create the backup disk: \(lastLine(result.error))") }
    }

    /// Attach the image and return where its volume is mounted.
    @discardableResult
    public static func attach(_ url: URL, password: String, readOnly: Bool = false, hidden: Bool = false) throws -> URL {
        var arguments = ["attach", "-stdinpass", "-plist", "-owners", "on"]
        if readOnly { arguments.append("-readonly") }
        if hidden { arguments.append("-nobrowse") }       // not on the desktop or in Finder's sidebar
        arguments.append(url.path)
        let result = Shell.run(hdiutil, arguments, input: password)
        guard result.succeeded,
              let plist = try? PropertyListSerialization.propertyList(
                from: Data(result.output.utf8), format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mount = entities.compactMap({ $0["mount-point"] as? String }).first
        else { throw DriveError.command("Could not open the backup disk: \(lastLine(result.error))") }
        return URL(fileURLWithPath: mount)
    }

    /// Eject the volume. A freshly attached volume is often briefly "busy" while macOS
    /// indexes it, so this keeps trying for a while before giving up.
    public static func detach(_ volume: URL, force: Bool = false, patience: TimeInterval = 30) throws {
        var arguments = ["detach", volume.path]
        if force { arguments.append("-force") }
        let deadline = Date().addingTimeInterval(patience)
        var result = Shell.run(hdiutil, arguments, timeout: 60)
        while !result.succeeded && FileManager.default.fileExists(atPath: volume.path) && Date() < deadline {
            sleep(2)
            result = Shell.run(hdiutil, arguments, timeout: 60)
        }
        guard result.succeeded || !FileManager.default.fileExists(atPath: volume.path) else {
            throw DriveError.command("Could not eject the backup disk: \(lastLine(result.error))")
        }
    }

    /// The whole-disk devices of all images attached from under `folder`.
    static func devices(ofImagesUnder folder: String) -> [String] {
        let result = Shell.run(hdiutil, ["info", "-plist"])
        guard let plist = try? PropertyListSerialization.propertyList(
                from: Data(result.output.utf8), format: nil) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return [] }
        let folder = URL(fileURLWithPath: folder).resolvingSymlinksInPath().path + "/"
        return images.compactMap { image in
            guard let path = image["image-path"] as? String,
                  URL(fileURLWithPath: path).resolvingSymlinksInPath().path.hasPrefix(folder),
                  let entities = image["system-entities"] as? [[String: Any]] else { return nil }
            return entities.compactMap { $0["dev-entry"] as? String }.min { ($0.count, $0) < ($1.count, $1) }
        }
    }

    /// Detach what is left of the image at `url` when its volume is gone: an image whose
    /// storage vanished under it (rclone killed, 2026-12-15 08:36) loses its volume but stays
    /// listed as attached. Returns how many were detached.
    @discardableResult
    public static func detachDead(of url: URL) -> Int {
        let result = Shell.run(hdiutil, ["info", "-plist"])
        guard let plist = try? PropertyListSerialization.propertyList(
                from: Data(result.output.utf8), format: nil) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return 0 }
        let target = url.resolvingSymlinksInPath().path
        var detached = 0
        for image in images {
            guard let path = image["image-path"] as? String,
                  URL(fileURLWithPath: path).resolvingSymlinksInPath().path == target,
                  let entities = image["system-entities"] as? [[String: Any]],
                  !entities.contains(where: { $0["mount-point"] is String }),
                  let device = entities.compactMap({ $0["dev-entry"] as? String }).min(by: { $0.count < $1.count })
            else { continue }
            if Shell.run(hdiutil, ["detach", device, "-force"], timeout: 60).succeeded { detached += 1 }
        }
        return detached
    }

    /// The disk images Time Machine keeps in a share's folder, one per Mac backed up.
    public static func backupBundles(in folder: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { ["sparsebundle", "backupbundle"].contains($0.pathExtension) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Where the image at `url` is attached right now, if it is.
    public static func attachedVolume(of url: URL) -> URL? {
        let result = Shell.run(hdiutil, ["info", "-plist"])
        guard let plist = try? PropertyListSerialization.propertyList(
                from: Data(result.output.utf8), format: nil) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return nil }
        let target = url.resolvingSymlinksInPath().path
        for image in images {
            guard let path = image["image-path"] as? String,
                  URL(fileURLWithPath: path).resolvingSymlinksInPath().path == target,
                  let entities = image["system-entities"] as? [[String: Any]] else { continue }
            if let mount = entities.compactMap({ $0["mount-point"] as? String }).first {
                return URL(fileURLWithPath: mount)
            }
        }
        return nil
    }

    private static func lastLine(_ text: String) -> String {
        text.split(separator: "\n").last.map(String.init) ?? "unknown error"
    }
}

/// Time Machine itself. Changing destinations needs an administrator, so those calls
/// go through the standard macOS password prompt.
public enum TimeMachine {
    private static let tmutil = "/usr/bin/tmutil"
    /// tmutil waits for Time Machine, which can wait on a network volume that no longer answers
    /// (a drive whose rclone is gone): no call to it may hold the app up for longer than this.
    static let tmutilTimeout: TimeInterval = 60

    /// The shell command that adds `volume` as a backup destination, keeping existing ones.
    public static func addDestinationCommand(volume: URL) -> String {
        "\(tmutil) setdestination -a \(quoted(volume.path))"
    }

    /// Add `volume` as a destination. macOS asks for an administrator password.
    /// The calling app needs Full Disk Access, or `tmutil` refuses.
    public static func addDestination(volume: URL) throws {
        let output = try runAsAdministrator(tmutil, ["setdestination", "-a", volume.path])
        if output.contains("Full Disk Access") { throw DriveError.command(needsFullDiskAccess) }
        if output.contains("could not be added") || output.contains("requires") {
            let text = output.split(separator: "\n").joined(separator: " ")
            throw DriveError.command("Time Machine did not accept the disk: \(text)")
        }
    }

    public static let needsFullDiskAccess =
        "Turn on Hugging Drive under Full Disk Access, reopen the app when macOS offers to, then click Add to Time Machine."

    /// Mount points of the destinations Time Machine currently has.
    public static func destinationMountPoints() -> [String] {
        Shell.run(tmutil, ["destinationinfo"], timeout: tmutilTimeout).output
            .split(separator: "\n")
            .filter { $0.hasPrefix("Mount Point") }
            .compactMap { $0.split(separator: ":", maxSplits: 1).last }
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// True when Time Machine has the share on `port` as a destination.
    public static func hasShareDestination(port: Int, share: String) -> Bool {
        Shell.run(tmutil, ["destinationinfo"], timeout: tmutilTimeout).output.contains("@127.0.0.1:\(port)/\(share)")
    }

    /// Add this Mac's own share as a destination. macOS asks for an administrator password.
    ///
    /// Two things are needed beyond `tmutil setdestination`. The address must be 127.0.0.1
    /// with the port written out: macOS refuses to connect to its own address on the standard
    /// port. And the login Time Machine saves in the system keychain leaves the port out, so
    /// the backup later cannot find it; it is replaced with one that names the port and lets
    /// the two system programs that mount the share read it.
    public static func addShareDestination(user: String, password: String, port: Int, share: String) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let secret = folder.appendingPathComponent("p"), script = folder.appendingPathComponent("add.sh")
        FileManager.default.createFile(atPath: secret.path, contents: Data(password.utf8), attributes: [.posixPermissions: 0o600])
        let keychain = "/Library/Keychains/System.keychain"
        // The system programs that mount the share for a backup. Their place differs between
        // macOS versions, and naming one that is not there makes the whole entry fail.
        let readers = ["/System/Library/CoreServices/NetAuthAgent.app/Contents/MacOS/NetAuthSysAgent",
                       "/System/Library/CoreServices/TimeMachine/backupd",
                       "/System/Library/CoreServices/backupd.bundle/Contents/Resources/backupd"]
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { "-T \(quoted($0))" }.joined(separator: " ")
        let text = """
        #!/bin/sh
        P=$(/bin/cat \(quoted(secret.path))); /bin/rm -f \(quoted(secret.path))
        \(tmutil) setdestination -a "smb://\(user):$P@127.0.0.1:\(port)/\(share)" 2>&1
        for path in /\(share) \(share); do
          /usr/bin/security delete-internet-password -s 127.0.0.1 -a \(quoted(user)) -p "$path" \(keychain) >/dev/null 2>&1
        done
        /usr/bin/security add-internet-password -U -s 127.0.0.1 -a \(quoted(user)) -P \(port) -r "smb " -p \(share) \\
          -D "Time Machine Network Password" -l "Hugging Drive backup share" \\
          \(readers) \\
          -w "$P" \(keychain) 2>&1 || echo "HD-KEYCHAIN-FAILED"
        """
        try text.write(to: script, atomically: true, encoding: .utf8)
        let output = try runAsAdministrator("/bin/sh", [script.path])
        if output.contains("HD-KEYCHAIN-FAILED") {
            throw DriveError.command("Time Machine's login for the backup share could not be saved.")
        }
        if output.contains("Full Disk Access") { throw DriveError.command(needsFullDiskAccess) }
        if output.contains("could not be added") || output.contains("requires") {
            let text = output.split(separator: "\n").joined(separator: " ")
            throw DriveError.command("Time Machine did not accept the backup share: \(text)")
        }
    }

    /// Take the share off Time Machine's list and delete its login from the system keychain.
    /// macOS asks for an administrator password. The backups themselves are not touched.
    public static func removeShareDestination(user: String, port: Int, share: String) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appendingPathComponent("remove.sh")
        let text = """
        #!/bin/sh
        find() { \(tmutil) destinationinfo | /usr/bin/awk '/^URL/ {hit = index($0, "@127.0.0.1:\(port)/\(share)") > 0} /^ID/ {if (hit) print $3; hit = 0}'; }
        # A destination with a backup still running or stopping is not removed, so stop first.
        if [ -n "$(find)" ]; then
          \(tmutil) stopbackup >/dev/null 2>&1
          n=0; while \(tmutil) status | /usr/bin/grep -q "Running = 1" && [ $n -lt 60 ]; do sleep 1; n=$((n+1)); done
        fi
        n=0
        while [ $n -lt 6 ]; do
          ID=$(find); [ -z "$ID" ] && break
          for one in $ID; do \(tmutil) removedestination "$one" 2>&1; done
          sleep 2; n=$((n+1))
        done
        [ -n "$(find)" ] && echo "HD-REMOVE-FAILED"
        for path in /\(share) \(share); do
          /usr/bin/security delete-internet-password -s 127.0.0.1 -a \(quoted(user)) -p "$path" /Library/Keychains/System.keychain >/dev/null 2>&1
        done
        exit 0
        """
        try text.write(to: script, atomically: true, encoding: .utf8)
        let output = try runAsAdministrator("/bin/sh", [script.path])
        if output.contains("Full Disk Access") { throw DriveError.command(needsFullDiskAccess) }
        if output.contains("HD-REMOVE-FAILED") {
            throw DriveError.command("Time Machine would not let go of the backup share. Try again in a minute.")
        }
    }

    /// Start a backup to the share on `port` only, whatever other destinations exist.
    @discardableResult
    public static func startBackup(port: Int, share: String) -> String {
        guard let id = destinationID(port: port, share: share) else {
            return "Time Machine does not list this drive's backup share."
        }
        let result = Shell.run(tmutil, ["startbackup", "--destination", id], timeout: tmutilTimeout)
        return result.output + result.error
    }

    /// Time Machine's ID for the share on `port`, if it is one of its destinations.
    public static func destinationID(port: Int, share: String) -> String? {
        destinationID(in: Shell.run(tmutil, ["destinationinfo"], timeout: tmutilTimeout).output, port: port, share: share)
    }

    /// Whether the running backup goes to this app's share. `known` is the share's destination ID as
    /// found earlier; Time Machine is asked only when that does not settle it. With the backup disk
    /// stuck `tmutil destinationinfo` did not answer within its minute, so with 14 GB free, falling to
    /// 7, no pause took hold: "stop skipped: ... ours none" (2026-12-31 15:55-15:57).
    public static func isOurs(running: String?, known: String?, ask: () -> String?) -> Bool {
        guard let running else { return false }
        return running == known || running == ask()
    }

    public static func destinationID(in info: String, port: Int, share: String) -> String? {
        var hit = false
        for line in info.split(separator: "\n") {
            if line.hasPrefix("URL") { hit = line.contains("@127.0.0.1:\(port)/\(share)") }
            if line.hasPrefix("ID"), hit,
               let id = line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) { return id }
        }
        return nil
    }

    /// The destination a running backup is going to, or nil when none runs.
    public static func runningDestinationID() -> String? {
        runningDestinationID(in: Shell.run(tmutil, ["status"], timeout: tmutilTimeout).output)
    }

    public static func runningDestinationID(in status: String) -> String? {
        guard status.contains("Running = 1") else { return nil }
        for line in status.split(separator: "\n") where line.contains("DestinationID = ") {
            return line.split(separator: "=").last?
                .trimmingCharacters(in: CharacterSet(charactersIn: " ;\""))
        }
        return nil
    }

    /// What Time Machine is doing right now: whether a backup runs and how much it has copied.
    public static func progress() -> (running: Bool, bytes: Int64) {
        let status = Shell.run(tmutil, ["status"], timeout: tmutilTimeout).output
        var bytes: Int64 = 0
        for line in status.split(separator: "\n") where line.contains(" bytes = ") {
            bytes = Int64(line.split(separator: "=").last?.trimmingCharacters(in: CharacterSet(charactersIn: " ;")) ?? "") ?? 0
        }
        return (status.contains("Running = 1"), bytes)
    }

    public static func startBackup() { Shell.run(tmutil, ["startbackup", "--auto"], timeout: tmutilTimeout) }
    public static func stopBackup() { Shell.run(tmutil, ["stopbackup"], timeout: tmutilTimeout) }

    /// Whether a backup is being stopped.
    public static func isStopping() -> Bool { isStopping(in: Shell.run(tmutil, ["status"], timeout: tmutilTimeout).output) }
    static func isStopping(in status: String) -> Bool { status.contains("BackupPhase = Stopping;") }

    /// Whether macOS has this app's share mounted, which it does only while Time Machine is
    /// using it.
    public static func shareIsMounted(port: Int, share: String) -> Bool {
        Shell.run("/sbin/mount", [], timeout: 10).output.contains("@127.0.0.1:\(port)/\(share) on ")
    }

    /// Where macOS has this app's share mounted.
    static func mountPoint(port: Int, share: String) -> String? {
        for line in Shell.run("/sbin/mount", [], timeout: 10).output.split(separator: "\n") {
            guard let start = line.range(of: "@127.0.0.1:\(port)/\(share) on "),
                  let end = line.range(of: " (", options: .backwards) else { continue }
            return String(line[start.upperBound..<end.lowerBound])
        }
        return nil
    }

    /// Before the share or the disk under it is taken away: stop a backup that is using it
    /// and wait for Time Machine to close its image and unmount the share. Taking them away
    /// while Time Machine is writing damages its backup beyond repair (seen 2026-12-08).
    /// macOS gives Time Machine 60 s to stop; when that is not enough it quits and leaves both open
    /// (2026-12-28 06:35:21), and nobody else closes them. Then they are closed here.
    /// `say` is told what was found, for the log. Returns whether the share is free.
    @discardableResult
    public static func letGo(port: Int, share: String, patience: TimeInterval = 120,
                             say: (String) -> Void = { _ in }) -> Bool {
        guard shareIsMounted(port: port, share: share) else { return true }
        let before = processID()
        stopBackup()
        let began = Date()
        var idleSince: Date?
        while Date().timeIntervalSince(began) < patience {
            if !shareIsMounted(port: port, share: share) { return true }
            if progress().running { idleSince = nil } else {
                let since = idleSince ?? Date()
                idleSince = since
                // After a stop it needs up to about 30 s more to close its disk, if it is still there.
                let quit = before != nil && processID() != before
                if Date().timeIntervalSince(since) >= (quit ? 5 : 45) {
                    let waited = Int(Date().timeIntervalSince(began))
                    say("Time Machine \(quit ? "quit" : "is idle") and left its disk open; closing it after \(waited) s")
                    let closed = closeLeftOpen(port: port, share: share, say: say)
                    say(closed ? "closed" : "could not close it")
                    return closed
                }
            }
            usleep(500_000)
        }
        say("Time Machine did not let go within \(Int(patience)) s")
        return false
    }

    private static func processID() -> String? {
        let found = Shell.run("/usr/bin/pgrep", ["-x", "backupd"], timeout: 10).output.trimmingCharacters(in: .whitespacesAndNewlines)
        return found.isEmpty ? nil : found
    }

    /// Eject the disks opened from images on the share, which writes out what is left, then unmount
    /// the share. Never by force: an open file means somebody still uses it.
    private static func closeLeftOpen(port: Int, share: String, say: (String) -> Void) -> Bool {
        guard let mount = mountPoint(port: port, share: share) else { return true }
        for device in DiskImage.devices(ofImagesUnder: mount) {
            let result = Shell.run("/usr/bin/hdiutil", ["detach", device], timeout: 60)
            if !result.succeeded { say("\(device): \(result.error.trimmingCharacters(in: .whitespacesAndNewlines))"); return false }
        }
        let result = Shell.run("/usr/sbin/diskutil", ["unmount", mount], timeout: 30)
        if !result.succeeded { say("share: \((result.error + result.output).trimmingCharacters(in: .whitespacesAndNewlines))") }
        return !shareIsMounted(port: port, share: share)
    }

    /// Run one tool as root and return what it printed. Uses Authorization Services, which
    /// starts the tool as a child of this app, so the app's privacy permissions (Full Disk
    /// Access) still apply to it. AppleScript's "with administrator privileges" does not
    /// keep them: `tmutil` then fails even when the app has Full Disk Access.
    /// Returns an empty string when the person cancels the password prompt.
    @discardableResult
    static func runAsAdministrator(_ tool: String, _ arguments: [String]) throws -> String {
        typealias Execute = @convention(c) (AuthorizationRef, UnsafePointer<CChar>, AuthorizationFlags,
                                            UnsafePointer<UnsafeMutablePointer<CChar>?>,
                                            UnsafeMutablePointer<UnsafeMutablePointer<FILE>?>?) -> OSStatus
        guard let library = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW),
              let symbol = dlsym(library, "AuthorizationExecuteWithPrivileges") else {
            throw DriveError.command("This macOS cannot ask for an administrator password here.")
        }
        let execute = unsafeBitCast(symbol, to: Execute.self)
        var reference: AuthorizationRef?
        guard AuthorizationCreate(nil, nil, [], &reference) == errAuthorizationSuccess, let reference else {
            throw DriveError.command("macOS did not allow an administrator request.")
        }
        defer { AuthorizationFree(reference, [.destroyRights]) }
        var cArguments: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        defer { cArguments.forEach { free($0) } }
        var pipe: UnsafeMutablePointer<FILE>?
        let status = execute(reference, tool, [], &cArguments, &pipe)
        if status == errAuthorizationCanceled { return "" }
        guard status == errAuthorizationSuccess else {
            throw DriveError.command("The administrator request failed (\(status)).")
        }
        var output = ""
        if let pipe {
            var buffer = [CChar](repeating: 0, count: 4096)
            while fgets(&buffer, 4096, pipe) != nil { output += String(cString: buffer) }
            fclose(pipe)
        }
        return output
    }

    static func quoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
