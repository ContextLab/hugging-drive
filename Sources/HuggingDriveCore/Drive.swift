import Foundation

/// Time Machine settings for a drive: an encrypted disk image stored in the bucket.
public struct BackupImage: Codable, Equatable {
    public var imageName: String      // file name inside the bucket, e.g. "Backup.sparsebundle"
    public var volumeName: String     // name of the volume when the image is attached
    public var sizeGB: Int
    /// Local port of the share Time Machine connects to. It is part of the destination's
    /// address, so it stays the same once chosen.
    public var sharePort: Int?
    /// The app stopped Time Machine until uploads catch up. Kept with the drive so a restart of
    /// the app (or the Mac) still lets the backup go on afterwards.
    public var pausedForUploads: Bool?
    /// A backup was running when the app restarted to finish an update: start it again once the
    /// drive is back.
    public var resumeAfterRestart: Bool?
    public init(imageName: String = "TimeMachine.sparsebundle", volumeName: String, sizeGB: Int, sharePort: Int? = nil) {
        self.imageName = imageName; self.volumeName = volumeName; self.sizeGB = sizeGB; self.sharePort = sharePort
    }
}

/// One bucket mounted as a drive. Holds no secrets; those live in the keychain.
public struct Drive: Codable, Equatable, Identifiable {
    public var id: String             // stable identifier, also the keychain account prefix
    public var name: String           // what the user sees
    public var namespace: String      // Hugging Face user or organization
    public var bucket: String
    /// A folder inside the bucket ("macs/alice"), so several Macs can each keep their own drive
    /// (and backup disk) in one bucket. Nil: the whole bucket. Lists saved before folders existed
    /// have no such key and load as whole-bucket drives.
    public var folder: String?
    public var cacheLimitGB: Int      // most local disk the drive may use for its cache
    /// 50 GB: with 20 GB, a backup paused for uploads every 15-20 min of copying, and each
    /// resume cost Time Machine 10-30 min (2026-12-11).
    public static let defaultCacheLimitGB = 50
    public var mountAtLogin: Bool
    public var backup: BackupImage?
    /// S3 endpoint override. Nil means the Hugging Face gateway for `namespace`.
    public var endpoint: String?

    public init(id: String = UUID().uuidString, name: String, namespace: String, bucket: String,
                folder: String? = nil,
                cacheLimitGB: Int = Drive.defaultCacheLimitGB, mountAtLogin: Bool = true,
                backup: BackupImage? = nil, endpoint: String? = nil) {
        self.id = id; self.name = name; self.namespace = namespace; self.bucket = bucket
        self.folder = folder
        self.cacheLimitGB = cacheLimitGB; self.mountAtLogin = mountAtLogin
        self.backup = backup; self.endpoint = endpoint
    }

    /// The bucket, "owner/bucket". Privacy, keys, the token form and the endpoint go by this,
    /// whatever folder the drive is.
    public var bucketID: String { "\(namespace)/\(bucket)" }
    /// What the drive shows: "owner/bucket", or "owner/bucket/folder".
    public var location: String { folder.map { "\(bucketID)/\($0)" } ?? bucketID }
    /// The path rclone is given after "HD:": the bucket, or the folder inside it.
    public var remotePath: String { folder.map { "\(bucket)/\($0)" } ?? bucket }
    public var resolvedEndpoint: String { endpoint ?? "https://\(namespace.lowercased()).s3.hf.co" }

    /// True when the two drives would show some of the same files: one is the other, or lies
    /// inside it. Two such mounts on one Mac would each keep and upload their own copies.
    /// Owners and buckets are compared without case, since Hugging Face names are not told apart
    /// by it; folders are compared exactly, as the bucket stores them.
    public func overlaps(_ other: Drive) -> Bool {
        guard namespace.lowercased() == other.namespace.lowercased(),
              bucket.lowercased() == other.bucket.lowercased() else { return false }
        let mine = folder?.split(separator: "/") ?? [], theirs = other.folder?.split(separator: "/") ?? []
        let shorter = min(mine.count, theirs.count)
        return Array(mine.prefix(shorter)) == Array(theirs.prefix(shorter))
    }

    /// Hugging Face's new-token form, filled in for one bucket: a fine-grained token that may
    /// read and write that bucket and nothing else. Opening it creates nothing; the person
    /// reviews the form and clicks Create token there.
    public static func tokenFormURL(namespace: String, bucket: String) -> URL {
        var parts = URLComponents(string: "https://huggingface.co/settings/tokens/new")!
        parts.queryItems = [
            URLQueryItem(name: "tokenType", value: "fineGrained"),
            URLQueryItem(name: "displayName", value: "Hugging Drive \(bucket)"),
            URLQueryItem(name: "repos", value: "bucket:\(namespace)/\(bucket)"),
            URLQueryItem(name: "repoPermissions", value: "repo.content.read"),
            URLQueryItem(name: "repoPermissions", value: "repo.write"),
        ]
        return parts.url!
    }

    /// Split "owner/bucket" or "owner/bucket/folder[/sub...]" (an hf:// or https:// link to a
    /// bucket also works). Every part uses letters, digits, "-", "_" and "."; none may be empty,
    /// and a folder part may not be "." or "..".
    public static func parseBucketID(_ text: String) throws -> (namespace: String, bucket: String, folder: String?) {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["hf://buckets/", "https://huggingface.co/buckets/", "huggingface.co/buckets/"] {
            if value.hasPrefix(prefix) { value.removeFirst(prefix.count) }
        }
        let parts = value.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard parts.count >= 2,
              parts.allSatisfy({ !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) }),
              !parts.dropFirst(2).contains(where: { $0 == "." || $0 == ".." })
        else { throw DriveError.invalidBucket(text) }
        let folder = parts.count > 2 ? parts.dropFirst(2).joined(separator: "/") : nil
        return (parts[0], parts[1], folder)
    }
}

/// S3 keys for a drive, generated on huggingface.co from an access token.
public struct Credentials: Equatable {
    public var accessKey: String
    public var secretKey: String
    public init(accessKey: String, secretKey: String) {
        self.accessKey = accessKey; self.secretKey = secretKey
    }

    /// A mix-up that can be told from the keys' shape, before asking Hugging Face: its S3
    /// access key IDs start with HFAK, and its access tokens (which are not S3 keys) with hf_.
    public var mixUpOnHuggingFace: String? {
        if accessKey.hasPrefix("hf_") || secretKey.hasPrefix("hf_") {
            return "That is a Hugging Face access token (it starts with hf_), not an S3 key. On the token's menu choose Generate S3 credentials, and enter the AWS access key ID and AWS secret access key it shows."
        }
        if secretKey.hasPrefix("HFAK") {
            return "The secret access key field holds an access key ID (it starts with HFAK). Enter the AWS secret access key shown beside it."
        }
        if !accessKey.hasPrefix("HFAK") {
            return "A Hugging Face access key ID starts with HFAK. Enter the AWS access key ID from Generate S3 credentials."
        }
        return nil
    }
}

/// Where a drive keeps things on this Mac.
public struct DrivePaths {
    public let root: URL          // application support
    public let caches: URL
    public let logs: URL
    public let mounts: URL        // parent of the mount points

    public init(root: URL, caches: URL, logs: URL, mounts: URL) {
        self.root = root; self.caches = caches; self.logs = logs; self.mounts = mounts
    }

    public static var standard: DrivePaths {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let library = home.appendingPathComponent("Library")
        return DrivePaths(
            root: library.appendingPathComponent("Application Support/HuggingDrive"),
            caches: library.appendingPathComponent("Caches/HuggingDrive"),
            logs: library.appendingPathComponent("Logs/HuggingDrive"),
            mounts: home.appendingPathComponent("HuggingDrive"))
    }

    /// Built without looking at the disk (`isDirectory:` given): the plain form asks the file
    /// system whether the path is a folder, and on a mount whose rclone has died that question
    /// is never answered. The engine's retry, which is what clears such a mount, then waited
    /// forever on its own queue (seen 2026-12-15 in the test that kills rclone).
    public func mountPoint(for drive: Drive) -> URL { mounts.appendingPathComponent(drive.name, isDirectory: true) }
    /// On the cache volume once there is one (`CacheVolume`), else in the home folder.
    public func cache(for drive: Drive) -> URL {
        CacheVolume.inUse(root: root) ? CacheVolume.mountPoint(root: root).appendingPathComponent(drive.id, isDirectory: true) : homeCache(for: drive)
    }
    func homeCache(for drive: Drive) -> URL { caches.appendingPathComponent(drive.id, isDirectory: true) }
    public func log(for drive: Drive) -> URL { logs.appendingPathComponent("\(drive.id).log") }
    public func imageURL(for drive: Drive) -> URL? {
        drive.backup.map { mountPoint(for: drive).appendingPathComponent($0.imageName, isDirectory: true) }
    }
}

/// The saved list of drives, and their secrets.
public final class DriveStore {
    public let paths: DrivePaths
    public let keychain: Keychain
    private var file: URL { paths.root.appendingPathComponent("drives.json") }

    public init(paths: DrivePaths = .standard, keychain: Keychain = Keychain()) {
        self.paths = paths; self.keychain = keychain
    }

    public func load() -> [Drive] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([Drive].self, from: data)) ?? []
    }

    public func save(_ drives: [Drive]) throws {
        try FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(drives).write(to: file, options: .atomic)
    }

    public func saveCredentials(_ credentials: Credentials, for drive: Drive) throws {
        try keychain.set(credentials.accessKey, for: "\(drive.id).access-key")
        try keychain.set(credentials.secretKey, for: "\(drive.id).secret-key")
    }

    public func credentials(for drive: Drive) -> Credentials? {
        guard let access = keychain.get("\(drive.id).access-key"),
              let secret = keychain.get("\(drive.id).secret-key") else { return nil }
        return Credentials(accessKey: access, secretKey: secret)
    }

    public func saveRecoveryKey(_ key: String, for drive: Drive) throws {
        try keychain.set(key, for: "\(drive.id).recovery-key")
    }

    public func recoveryKey(for drive: Drive) -> String? { keychain.get("\(drive.id).recovery-key") }

    /// Forget a drive's secrets. The bucket and its contents are not touched.
    public func deleteSecrets(for drive: Drive) {
        for suffix in ["access-key", "secret-key", "recovery-key"] {
            keychain.delete("\(drive.id).\(suffix)")
        }
    }
}

public enum Privacy {
    /// Refuse a bucket that anyone can read. Hugging Face answers an anonymous request
    /// for a private (or missing) bucket with 401, and for a public one with 200.
    public static func isPubliclyReadable(namespace: String, bucket: String) -> Bool {
        guard let url = URL(string: "https://huggingface.co/api/buckets/\(namespace)/\(bucket)") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = "GET"
        let semaphore = DispatchSemaphore(value: 0)
        var isPublic = false
        let session = URLSession(configuration: .ephemeral)   // no cookies, no stored credentials
        session.dataTask(with: request) { _, response, _ in
            isPublic = (response as? HTTPURLResponse)?.statusCode == 200
            semaphore.signal()
        }.resume()
        semaphore.wait()
        return isPublic
    }
}
