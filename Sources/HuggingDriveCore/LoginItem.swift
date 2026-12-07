import Foundation

/// Opens the app quietly when the user logs in, so drives mount by themselves.
/// A plain launch agent: it works for any copy of the app, signed or not.
public struct LoginItem {
    public static let label = "com.contextlab.hugging-drive"
    public let plist: URL

    public init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/LaunchAgents")) {
        plist = directory.appendingPathComponent("\(Self.label).plist")
    }

    public var isEnabled: Bool { FileManager.default.fileExists(atPath: plist.path) }

    public func enable(appBundle: URL) throws {
        let contents: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": ["/usr/bin/open", "-g", "-a", appBundle.path, "--args", "--background"],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
        ]
        try FileManager.default.createDirectory(at: plist.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0)
            .write(to: plist, options: .atomic)
    }

    public func disable() { try? FileManager.default.removeItem(at: plist) }
}

/// Decides when a running backup should pause so local disk does not fill while
/// uploads lag behind what Time Machine is writing.
public enum DiskGuard {
    public static let minimumFreeBytes: Int64 = 5_000_000_000

    public static func shouldPauseBackup(freeBytes: Int64, pendingUploads: Int) -> Bool {
        pendingUploads > 0 && freeBytes < minimumFreeBytes
    }

    public static func freeBytes(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? .max
    }
}
