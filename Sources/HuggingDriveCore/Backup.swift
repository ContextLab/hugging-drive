import Foundation

/// The encrypted disk image that Time Machine backs up to. It is a "sparse bundle":
/// a folder of 8 MB pieces, so a backup only uploads the pieces that changed.
public enum DiskImage {
    private static let hdiutil = "/usr/bin/hdiutil"

    /// Create a new encrypted APFS image at `url` that can grow to `sizeGB`.
    public static func create(at url: URL, sizeGB: Int, volumeName: String, password: String) throws {
        let result = Shell.run(hdiutil, [
            "create", "-size", "\(sizeGB)g", "-type", "SPARSEBUNDLE", "-fs", "APFS",
            "-volname", volumeName, "-encryption", "AES-256", "-stdinpass", url.path,
        ], input: password)
        guard result.succeeded else { throw DriveError.command("Could not create the backup disk: \(lastLine(result.error))") }
    }

    /// Attach the image and return where its volume is mounted.
    @discardableResult
    public static func attach(_ url: URL, password: String, readOnly: Bool = false) throws -> URL {
        var arguments = ["attach", "-stdinpass", "-plist", "-owners", "on"]
        if readOnly { arguments.append("-readonly") }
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
        var result = Shell.run(hdiutil, arguments)
        while !result.succeeded && FileManager.default.fileExists(atPath: volume.path) && Date() < deadline {
            sleep(2)
            result = Shell.run(hdiutil, arguments)
        }
        guard result.succeeded || !FileManager.default.fileExists(atPath: volume.path) else {
            throw DriveError.command("Could not eject the backup disk: \(lastLine(result.error))")
        }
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

    /// The shell command that adds `volume` as a backup destination, keeping existing ones.
    public static func addDestinationCommand(volume: URL) -> String {
        "\(tmutil) setdestination -a \(quoted(volume.path))"
    }

    /// Add `volume` as a destination. macOS asks for an administrator password.
    public static func addDestination(volume: URL) throws {
        try runAsAdministrator(addDestinationCommand(volume: volume),
                               prompt: "Hugging Drive wants to add this drive as a Time Machine backup disk.")
    }

    /// Mount points of the destinations Time Machine currently has.
    public static func destinationMountPoints() -> [String] {
        Shell.run(tmutil, ["destinationinfo"]).output
            .split(separator: "\n")
            .filter { $0.hasPrefix("Mount Point") }
            .compactMap { $0.split(separator: ":", maxSplits: 1).last }
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    public static func startBackup() { Shell.run(tmutil, ["startbackup", "--auto"]) }
    public static func stopBackup() { Shell.run(tmutil, ["stopbackup"]) }

    static func runAsAdministrator(_ command: String, prompt: String) throws {
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with prompt \"\(prompt)\" with administrator privileges"
        let result = Shell.run("/usr/bin/osascript", ["-e", script])
        guard result.succeeded else {
            if result.error.contains("-128") { return }       // the person pressed Cancel
            throw DriveError.command("Time Machine did not accept the drive: \(result.error.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    static func quoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
