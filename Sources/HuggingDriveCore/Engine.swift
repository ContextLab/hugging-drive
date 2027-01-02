import Foundation
import Network

/// What a drive is doing, in terms a person can read in a menu.
public enum DriveState: Equatable {
    case stopped
    case waitingForNetwork
    case connecting
    case mounted
    case reconnecting          // the mount stopped and is being brought back quietly
    case waitingForCache       // its cache is on a volume that cannot be opened now

    public var label: String {
        switch self {
        case .stopped: return "Not mounted"
        case .waitingForNetwork: return "Waiting for the internet"
        case .connecting: return "Connecting"
        case .mounted: return "Mounted"
        case .reconnecting: return "Reconnecting"
        case .waitingForCache: return "Waiting for its cache volume"
        }
    }
}

/// Uploads that have not reached the bucket yet.
public struct UploadStatus: Equatable {
    public var inProgress: Int
    public var queued: Int
    public var cacheBytes: Int64      // everything in the cache, uploaded or not
    public var unsentBytes: Int64     // written here and not yet in the bucket
    public var bytesPerSecond: Double? = nil  // how fast what is left to send is falling (set by the app)
    public var pending: Int { inProgress + queued }

    public init(inProgress: Int, queued: Int, cacheBytes: Int64, unsentBytes: Int64, bytesPerSecond: Double? = nil) {
        self.inProgress = inProgress; self.queued = queued
        self.cacheBytes = cacheBytes; self.unsentBytes = unsentBytes; self.bytesPerSecond = bytesPerSecond
    }
}

/// How fast what is left to send falls, from samples of it over time. While a backup is paused
/// nothing new is written, so this is the upload speed, and it says when the backup goes on. A
/// rise (new writes) starts the measurement again.
public struct DrainRate: Equatable {
    public private(set) var since: Date?
    public private(set) var from: Int64 = 0
    public init() {}

    public mutating func sample(unsentBytes: Int64, at now: Date = Date()) -> Double? {
        guard let start = since, unsentBytes <= from else { since = now; from = unsentBytes; return nil }
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= RateEstimate.warmUp, unsentBytes < from else { return nil }
        return Double(from - unsentBytes) / elapsed
    }
}

/// Work rclone does before a drive appears: it goes through each file still saved in the
/// cache from last time. An interrupted backup leaves thousands, and this takes minutes.
public struct Preparation: Equatable {
    public var checked: Int
    public var total: Int
    public var fraction: Double { total > 0 ? min(1, Double(checked) / Double(total)) : 0 }
}

/// Keeps one bucket mounted: starts rclone, restarts it if it stops, waits out
/// network outages, and never surfaces an error dialog. rclone's cache holds every
/// write on disk until it is uploaded, including across a crash or restart.
public final class DriveEngine {
    public let drive: Drive
    public let paths: DrivePaths
    public var onStateChange: ((DriveState) -> Void)?
    /// Seconds a write waits before upload starts (short in tests).
    public var writeBackSeconds = 5
    /// Writes wait while more than this is waiting to upload (rclone --vfs-write-backlog); nil:
    /// half the cache limit in use.
    public var writeBacklogBytes: Int64?
    /// The cache limit of the running mount, fitted to the free space when it started; nil
    /// before the first mount attempt.
    public var cacheFit: CacheFit? { queue.sync { _cacheFit } }
    /// More rclone options (tests use --bwlimit to make the upload slow).
    public var extraArguments: [String] = []

    private let credentials: Credentials
    private let keychain: Keychain
    private let rclone: String
    private let queue = DispatchQueue(label: "hugging-drive.engine")
    private let monitor = NWPathMonitor()
    private var process: Process?
    private var wanted = false
    private var online = true
    private var retryDelay: TimeInterval = 2
    private var controlPort = 0
    private let controlPassword = Keychain.generateRecoveryKey(groups: 4)
    private var _state: DriveState = .stopped
    private var _cacheFit: CacheFit?
    private var logStart: UInt64 = 0          // where this launch's lines begin in the log
    private var savedFiles = 0                // files in the cache when this launch began
    private var logSeen: UInt64 = 0           // log size at the last patience check

    public var state: DriveState { queue.sync { _state } }
    public var mountPoint: URL { paths.mountPoint(for: drive) }

    public init(drive: Drive, credentials: Credentials, paths: DrivePaths = .standard,
                keychain: Keychain = Keychain()) throws {
        guard let rclone = Shell.rclone else { throw DriveError.rcloneNotInstalled }
        self.drive = drive; self.credentials = credentials; self.paths = paths; self.rclone = rclone
        self.keychain = keychain
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.online = path.status == .satisfied
            if self.wanted && self.process == nil { self.attempt() }   // back online: reconnect now
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }

    /// Mount the drive and keep it mounted until `stop()`.
    public func start() {
        queue.async {
            self.wanted = true
            self.retryDelay = 2
            if self.process == nil { self.attempt() }
        }
    }

    /// Unmount. Writes still waiting to upload stay in the cache and go up on the next mount.
    public func stop() {
        queue.sync {
            wanted = false
            if let process, process.isRunning {
                unmountDirectly()
                if isMounted {                            // last resort: rclone's own unmount
                    process.terminate()
                    let deadline = Date().addingTimeInterval(20)
                    while process.isRunning && Date() < deadline { usleep(100_000) }
                }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            process = nil
            forceUnmountIfStale()
            setState(.stopped)
        }
    }

    /// Forget the running rclone without stopping it, as a force-quit app would. Tests only.
    func abandonForTesting() {
        queue.sync { wanted = false; process?.terminationHandler = nil; process = nil }
    }

    /// True when the mount point is a live mount (not just an empty folder).
    public var isMounted: Bool { Self.isMountPoint(mountPoint.path) }

    public static func isMountPoint(_ path: String) -> Bool {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return false }
        let mountedOn = withUnsafeBytes(of: &info.f_mntonname) { raw in
            String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        }
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return mountedOn == resolved || mountedOn == path || mountedOn == "/private" + path
    }

    /// Ask the running rclone how much is still waiting to upload. Nil if it is not running.
    /// How far rclone has got through the saved files, while the drive is being brought up.
    /// Nothing once it is mounted, or when the cache held too little to be worth showing.
    public func preparation() -> Preparation? {
        let (state, start, total) = queue.sync { (_state, logStart, savedFiles) }
        guard state == .connecting || state == .reconnecting, total >= 50 else { return nil }
        return Preparation(checked: Self.filesChecked(in: paths.log(for: drive), from: start), total: total)
    }

    /// Lines rclone writes as it takes up each saved file, counted from one place in its log.
    static func filesChecked(in log: URL, from start: UInt64) -> Int {
        guard let handle = try? FileHandle(forReadingFrom: log) else { return 0 }
        defer { try? handle.close() }
        // rclone starts a new file when the log reaches its size limit: count that one whole.
        let first = start <= size(of: log) ? start : 0
        guard (try? handle.seek(toOffset: first)) != nil, let data = try? handle.readToEnd() else { return 0 }
        let marker = Data("vfs cache: queuing for upload".utf8)
        var count = 0
        var from = data.startIndex
        while let found = data.range(of: marker, in: from..<data.endIndex) { count += 1; from = found.upperBound }
        return count
    }

    /// Files waiting in a drive's cache (rclone keeps one record per file).
    static func savedFileCount(in cache: URL) -> Int {
        let records = cache.appendingPathComponent("vfsMeta")
        var count = 0
        FileWalk.files(in: records) { _, _ in count += 1 }
        return count
    }

    static func size(of file: URL) -> UInt64 {
        ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.uint64Value ?? 0
    }

    public func uploadStatus() -> UploadStatus? {
        guard let stats = control("vfs/stats"), let cache = stats["diskCache"] as? [String: Any],
              let queue = control("vfs/queue") else { return nil }
        let unsent = (queue["queue"] as? [[String: Any]] ?? [])
            .reduce(Int64(0)) { $0 + ((($1["size"]) as? NSNumber)?.int64Value ?? 0) }
        return UploadStatus(
            inProgress: (cache["uploadsInProgress"] as? NSNumber)?.intValue ?? 0,
            queued: (cache["uploadsQueued"] as? NSNumber)?.intValue ?? 0,
            cacheBytes: (cache["bytesUsed"] as? NSNumber)?.int64Value ?? 0,
            unsentBytes: unsent)
    }

    /// Wait until everything written to the running drive is in the bucket, by rclone's queue and by
    /// its records: a file just written is in the records first. False after `seconds`.
    public func waitUntilUploaded(seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            if uploadStatus()?.pending == 0, CacheVolume.unsentFiles(in: paths.cache(for: drive)) == 0 { return true }
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// The running cache's size limit, in bytes; with `bytes`, sets it first, and rclone empties
    /// uploaded files, oldest first, until the cache fits (rclone patch 04). nil if rclone does
    /// not answer.
    @discardableResult
    public func setCacheLimit(bytes: Int64?) -> Int64? {
        let parameters: [String: Any] = bytes.map { ["size": "\($0)B"] } ?? [:]
        return (control("vfs/cache-max-size", parameters)?["size"] as? NSNumber)?.int64Value
    }

    /// How much may wait to upload before writes to the running drive wait, in bytes; with `bytes`,
    /// sets it first, and writers that are waiting go on at once if it rose (rclone patch 05).
    /// nil if rclone does not answer.
    @discardableResult
    public func setWriteBacklog(bytes: Int64?) -> Int64? {
        let parameters: [String: Any] = bytes.map { ["size": "\($0)B"] } ?? [:]
        return (control("vfs/write-backlog", parameters)?["size"] as? NSNumber)?.int64Value
    }

    /// The part of a drive's cache folder rclone's size limit is about. Beside it are small records
    /// and the list of NFS handles: 551,000 files, 2.3 GB on 2026-12-14, slow to walk each minute.
    static func cachedFiles(in folder: URL) -> URL { folder.appendingPathComponent("vfs") }

    /// Fit the cache limit to the space free now, as at mount but in rclone's own count of what
    /// the cache holds, and give it to the running rclone, with the write limit that goes with it. The app calls this every minute:
    /// other use of the Mac took free space to 16.9 GB with 68 GB cached and a backup paused
    /// (2026-12-14 07:51); rclone's free-space limit instead emptied the whole cache (14:44).
    @discardableResult
    public func refitCache(backupRunning: Bool = false) -> CacheFit? {
        guard let status = uploadStatus() else { return nil }
        let counted = status.cacheBytes
        let held = DiskGuard.heldGB(inUseGB: backupRunning ? cacheFit?.limitGB : nil, unsentBytes: status.unsentBytes,
                                    ownVolume: CacheVolume.inUse(root: paths.root))
        let folder = paths.cache(for: drive)
        let fit = DiskGuard.fitCache(chosenGB: drive.cacheLimitGB, freeBytes: DiskGuard.freeBytes(at: folder),
                                     cachedBytes: DiskGuard.bytesOnDisk(in: Self.cachedFiles(in: folder)),
                                     countedBytes: counted, inUseGB: held)
        // rclone reads a byte count slightly inexactly (see cacheLimitArgument), so not compared exactly.
        guard let set = setCacheLimit(bytes: fit.rcloneLimitBytes),
              abs(Double(set - fit.rcloneLimitBytes)) <= Double(fit.rcloneLimitBytes) * 0.001 else { return nil }
        // The write limit is half the cache limit (see writeBacklog) and follows it. Set only at
        // launch, it stayed at 5 GB after a launch with the disk nearly full, while the cache
        // limit rose to 43 GB: Time Machine's pieces then waited about 7 min to upload instead of
        // 30, and were uploaded 2.2 times an hour each instead of once (2026-12-14 20:45).
        if writeBacklogBytes == nil { setWriteBacklog(bytes: Self.writeBacklog(limitGB: fit.limitGB)) }
        queue.sync { _cacheFit = fit }
        return fit
    }

    /// The options the running rclone uses, as it reports them.
    func runningOptions() -> [String: Any]? { control("options/get") }

    /// One call to rclone's control port; nil if rclone is not running or does not answer.
    private func control(_ command: String, _ parameters: [String: Any] = [:]) -> [String: Any]? {
        let port = queue.sync { controlPort }
        guard port != 0, let url = URL(string: "http://127.0.0.1:\(port)/\(command)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "POST"
        let login = Data("hd:\(controlPassword)".utf8).base64EncodedString()
        request.setValue("Basic \(login)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: parameters)
        let semaphore = DispatchSemaphore(value: 0)
        var answer: [String: Any]?
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200, let data {
                answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            }
            semaphore.signal()
        }.resume()
        semaphore.wait()
        return answer
    }

    /// Writes to a drive wait while more than half its cache limit is waiting to upload, so a
    /// backup or a copy goes at the speed of the upload, as to a network disk. Without this,
    /// rclone takes writes as fast as the Mac's disk allows; Time Machine filled the cache and had
    /// to be paused and resumed, each resume costing it 10-30 min (2026-12-11). The other half
    /// keeps room for files being read. A single file bigger than this still goes through: rclone
    /// uploads files whole, so its writer does not wait for its own file.
    public static func writeBacklog(limitGB: Int) -> Int64 { Int64(limitGB) * 500_000_000 }

    /// rclone's option for it; a negative value leaves it off (tests compare with and without).
    static func backlogArguments(_ bytes: Int64) -> [String] {
        bytes < 0 ? [] : ["--vfs-write-backlog", "\(bytes)B"]
    }

    static func cacheLimitArgument(gigabytes: Int) -> String { "\(Int64(gigabytes) * 1_000_000_000)B" }

    /// Seconds without a byte after which rclone gives a connection up (`--timeout`).
    static let silentConnectionSeconds = 15

    /// A read of a backup disk waits for the network as long as it takes (a week): one that fails while
    /// macOS mounts the disk makes it mount an older state and write on, as after a night asleep on
    /// 2026-12-29. A drive used in Finder gives an error after rclone's 5 minutes instead
    /// (patches/rclone/13 and 15).
    static func offlineArguments(for drive: Drive) -> [String] {
        drive.backup == nil ? [] : ["--vfs-offline-wait", "168h"]
    }

    /// How long rclone trusts its list of a folder's files. By default it lists each folder again
    /// from the bucket every 5 minutes; for a backup drive that is ~100,000 pieces each time, many
    /// requests against Hugging Face's rate limits for nothing, since only this Mac writes to it.
    /// Other drives keep the default, so files others add to a shared bucket still show up.
    /// (First added on 2026-12-10 for pieces rclone threw away after uploading them; that turned
    /// out to be the bug patches/rclone/02-vfs-reload-object.patch fixes, not the re-listing.)
    static func listingArguments(for drive: Drive) -> [String] {
        drive.backup != nil ? ["--dir-cache-time", "87600h"] : []
    }

    /// rclone's settings for a drive. The keys travel in the environment: not on the
    /// command line (visible to every user in `ps`) and not in a file.
    static func environment(for drive: Drive, credentials: Credentials) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["RCLONE_CONFIG_HD_TYPE"] = "s3"
        environment["RCLONE_CONFIG_HD_PROVIDER"] = "Other"
        environment["RCLONE_CONFIG_HD_ENDPOINT"] = drive.resolvedEndpoint
        environment["RCLONE_CONFIG_HD_ACCESS_KEY_ID"] = credentials.accessKey
        environment["RCLONE_CONFIG_HD_SECRET_ACCESS_KEY"] = credentials.secretKey
        environment["RCLONE_CONFIG_HD_REGION"] = "us-east-1"
        environment["RCLONE_CONFIG_HD_FORCE_PATH_STYLE"] = "true"
        environment["RCLONE_CONFIG_HD_LIST_VERSION"] = "2"
        environment["RCLONE_CONFIG_HD_UPLOAD_CUTOFF"] = "256M"
        environment["RCLONE_CONFIG_HD_CHUNK_SIZE"] = "256M"
        environment["RCLONE_CONFIG"] = "/dev/null"        // ignore any personal rclone config
        return environment
    }

    /// Check that the keys can list the bucket, before anything is saved or mounted.
    public static func canOpen(_ drive: Drive, with credentials: Credentials) throws -> Bool {
        try openProblem(drive, with: credentials) == nil
    }

    /// Try to list the bucket. Returns nil when it opens, or what the storage service said.
    /// For a folder drive this lists the bucket too, not the folder: keys are given per bucket,
    /// and a folder nobody has written to yet does not exist in the bucket (S3 has no empty
    /// folders), which a service may answer with "not found". Such a folder mounts as an empty
    /// drive (rclone takes a missing folder for an empty one) and is made by the first file.
    public static func openProblem(_ drive: Drive, with credentials: Credentials,
                                   log: URL? = nil) throws -> String? {
        guard let rclone = Shell.rclone else { throw DriveError.rcloneNotInstalled }
        let arguments = ["lsf", "HD:\(drive.bucket)", "--max-depth", "1",
                         "--retries", "1", "--low-level-retries", "2", "--contimeout", "10s"]
        let environment = environment(for: drive, credentials: credentials)
        let result = Shell.run(rclone, arguments, environment: environment)
        if result.succeeded { return nil }
        if let log {
            // Ask once more and keep the service's full answer, so a refusal can be diagnosed.
            // rclone leaves the sign-in header out of this unless told otherwise; the secret key
            // is never sent at all, and both keys are removed from the text to be sure.
            let detail = Shell.run(rclone, arguments + ["-vv", "--dump", "responses"], environment: environment)
            var text = "\(Date()) could not open \(drive.bucketID) at \(drive.resolvedEndpoint)\n\(detail.error)\n"
            for secret in [credentials.secretKey, credentials.accessKey] where !secret.isEmpty {
                text = text.replacingOccurrences(of: secret, with: "<removed>")
            }
            try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? text.write(to: log, atomically: true, encoding: .utf8)
        }
        return explain(result.error + result.output, bucket: drive.bucketID)
    }

    /// Turn the storage service's answer into a sentence that says which part to fix.
    /// The codes are the S3 ones Hugging Face's gateway returns.
    static func explain(_ text: String, bucket: String) -> String {
        let sentence = sentence(for: text, bucket: bucket)
        // The service's own words go along, so a report of the message is enough to diagnose it.
        guard let range = text.range(of: "api error ") else { return sentence }
        let said = text[range.upperBound...].prefix { $0 != "\n" }.prefix(80)
        return "\(sentence) (Hugging Face said: \(said))"
    }

    private static func sentence(for text: String, bucket: String) -> String {
        if text.contains("InvalidAccessKeyId") {
            return "Hugging Face did not accept these keys for \(bucket): it does not recognize this access key ID. Generate S3 credentials again and use the new pair."
        }
        if text.contains("SignatureDoesNotMatch") {
            return "Hugging Face did not accept these keys for \(bucket): the secret access key does not match the access key ID. Copy both again from the same pair."
        }
        if text.contains("AccessDenied") || text.contains("StatusCode: 403") {
            return "Hugging Face did not accept these keys for \(bucket): access was denied. Give the token they came from read and write access to that bucket."
        }
        if text.contains("NoSuchBucket") || text.contains("StatusCode: 404") || text.contains("directory not found") {
            return "Hugging Face has no bucket \(bucket) that these keys can see. If the name is right, the token behind the keys is not allowed to use it: a fine-grained token needs read and write access to the bucket's owner, and to its resource group if it is in one. Change the token's permissions, then generate S3 credentials again."
        }
        if text.contains("no such host") || text.contains("dial tcp") || text.contains("timeout") || text.contains("i/o timeout") {
            return "Hugging Face could not be reached. Check the internet connection and try again."
        }
        let last = text.split(separator: "\n").last.map(String.init) ?? "no details"
        return "The bucket \(bucket) could not be opened: \(last)"
    }

    // MARK: - Supervision (always on `queue`)

    private func setState(_ new: DriveState) {
        guard new != _state else { return }
        _state = new
        let callback = onStateChange
        DispatchQueue.main.async { callback?(new) }
    }

    private func attempt() {
        guard wanted, process == nil else { return }
        guard online else { setState(.waitingForNetwork); return }
        setState(_state == .stopped ? .connecting : .reconnecting)
        forceUnmountIfStale()
        // Never start without the volume its cache is on: files still waiting to upload are
        // there, and rclone with an empty cache would show the bucket's older ones.
        guard CacheVolume.ready(root: paths.root, keychain: keychain) else {
            scheduleRetry()
            setState(.waitingForCache)
            return
        }
        let manager = FileManager.default
        for directory in [mountPoint, paths.cache(for: drive), paths.logs] {
            try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        controlPort = Self.freePort()
        // Fitted again at each mount, so a remount picks up space freed since (2026-12-13: a
        // 50 GB cache on a Mac with ~23 GB free took it under macOS's purge level).
        let cacheFolder = paths.cache(for: drive)
        let fit = DiskGuard.fitCache(chosenGB: drive.cacheLimitGB, freeBytes: DiskGuard.freeBytes(at: cacheFolder),
                                     cachedBytes: DiskGuard.bytesOnDisk(in: Self.cachedFiles(in: cacheFolder)))
        _cacheFit = fit

        let launch = Process()
        launch.executableURL = URL(fileURLWithPath: rclone)
        launch.arguments = [
            "nfsmount", "HD:\(drive.remotePath)", mountPoint.path,
            "-o", "locallocks",                           // disk images need file locks
            // rclone opens the file and saves its cache record for every NFS request. At the
            // default 32 KB that is ~32,000 of each per GB (each also inspected by any
            // real-time malware scanner): sustained writes ran at 24-108 MB/s and Time
            // Machine's flushes timed out (2026-12-09). 1 MB requests: ~290 MB/s.
            "-o", "rsize=1048576", "-o", "wsize=1048576",
            "--volname", drive.name,
            "--vfs-cache-mode", "full",                   // every write lands on disk first
            // In bytes: rclone reads "20G" as 20 GiB (21.5 GB), more than the 20 GB the app shows
            // and paces uploads by (seen 2026-12-11: "Cache: 21.5 GB of 20 GB").
            // The limit fitted to the free space at this mount, not always the one chosen.
            "--vfs-cache-max-size", Self.cacheLimitArgument(gigabytes: fit.limitGB),
            // Only the size limit empties the cache, least recently read first. rclone's default
            // also dropped every file not read for an hour: Time Machine backs up hourly, found the
            // pieces of its disk gone each time and, on 2026-12-12 16:09, gave up waiting while
            // they came back from the bucket one at a time ("missing band 0", result 26).
            "--vfs-cache-max-age", "87600h",
            // Hugging Face's gateway keeps no modification time on an object. Without these,
            // rclone fails to read one each time it opens a file that is already in the bucket,
            // takes its cached copy for out of date and downloads the file again (seen 2026-12-08:
            // 2,100 re-downloads of 8 MB pieces in ten minutes). Compare by size and checksum.
            "--vfs-fast-fingerprint", "--use-server-modtime",
            // rclone's default in-memory NFS handle cache costs every request time in
            // proportion to the handles given out, one per file touched. A Time Machine disk
            // has tens of thousands of bands: on 2026-12-09 writes had fallen to ~3 MB/s, Time
            // Machine's flushes over SMB timed out twice (ETIMEDOUT) and the backup failed.
            // The disk cache finds a handle by a hash of its path, and keeps handles valid
            // across an rclone restart.
            "--nfs-cache-type", "disk",
            "--vfs-write-back", "\(writeBackSeconds)s",
            // The most uploads at once; rclone runs fewer on a slow connection or while a read
            // waits for a download (patches/rclone/11-vfs-uploads-adapt.patch).
            "--transfers", "8",
            "--cache-dir", paths.cache(for: drive).path,
            "--log-file", paths.log(for: drive).path, "--log-level", "INFO",
            // At INFO rclone logs every write it queues: 1 GB in the first day of a backup.
            "--log-file-max-size", "100M", "--log-file-max-backups", "1",
            "--retries", "10", "--low-level-retries", "20",
            // A connection that says nothing for this long is given up and the request sent again
            // on a new one. rclone's default is 5 minutes: after a 2-minute sleep on 2026-12-16 a
            // download waited 2 min 45 s on its dead connection, a file open in the share took
            // 55 s, and Time Machine dropped the share (code 26). Measured by
            // scripts/stalled-connection-test.sh: stalled past 120 s by default, 14 s with 15s.
            "--timeout", "\(Self.silentConnectionSeconds)s",
            "--rc", "--rc-addr", "127.0.0.1:\(controlPort)",
        ] + Self.listingArguments(for: drive)
          + Self.offlineArguments(for: drive)
          + Self.backlogArguments(writeBacklogBytes ?? Self.writeBacklog(limitGB: fit.limitGB))
          + extraArguments
        var environment = Self.environment(for: drive, credentials: credentials)
        // The control port's login also goes through the environment, never the command line.
        environment["RCLONE_RC_USER"] = "hd"
        environment["RCLONE_RC_PASS"] = controlPassword
        launch.environment = environment
        launch.standardInput = FileHandle.nullDevice
        launch.standardOutput = FileHandle.nullDevice
        launch.standardError = FileHandle.nullDevice
        launch.terminationHandler = { [weak self] finished in
            self?.queue.async { self?.processEnded(finished) }
        }
        logStart = Self.size(of: paths.log(for: drive))
        logSeen = logStart
        savedFiles = Self.savedFileCount(in: paths.cache(for: drive))
        do { try launch.run() } catch { scheduleRetry(); return }
        process = launch
        waitForMount(of: launch, until: Date().addingTimeInterval(Self.mountPatience))
    }

    /// How long rclone may go without the drive appearing and without writing to its log.
    /// With many files saved in the cache (an interrupted backup leaves thousands) rclone
    /// works for minutes before the drive appears, logging as it goes. Stopping it then only
    /// starts that work again, so it is stopped only when it has gone quiet.
    static let mountPatience: TimeInterval = 90

    private func waitForMount(of launch: Process, until deadline: Date) {
        queue.asyncAfter(deadline: .now() + 0.5) {
            guard self.process === launch, launch.isRunning else { return }
            if self.isMounted {
                self.retryDelay = 2
                self.setState(.mounted)
            } else if Date() < deadline {
                self.waitForMount(of: launch, until: deadline)
            } else {
                let size = Self.size(of: self.paths.log(for: self.drive))
                if size != self.logSeen {                 // still working (or log rotated): keep waiting
                    self.logSeen = size
                    self.waitForMount(of: launch, until: Date().addingTimeInterval(Self.mountPatience))
                } else {
                    launch.terminate()                    // quiet and never mounted: start over
                }
            }
        }
    }

    private func processEnded(_ finished: Process) {
        guard process === finished else { return }
        process = nil
        controlPort = 0
        guard wanted else { return }
        scheduleRetry()
    }

    private func scheduleRetry() {
        setState(online ? .reconnecting : .waitingForNetwork)
        let delay = retryDelay
        retryDelay = min(retryDelay * 2, 60)
        queue.asyncAfter(deadline: .now() + delay) { self.attempt() }
    }

    /// Clear what an earlier run left behind: an rclone that outlived the app that started
    /// it (the app was force-quit), and a dead mount point that would block the next mount.
    /// Stopping that rclone loses nothing: its pending uploads are in the cache.
    private func forceUnmountIfStale() {
        let leftovers = Self.mountProcesses(remote: drive.remotePath, mountPoint: mountPoint.path)
        if !leftovers.isEmpty { releaseBackup(); unmountDirectly() }
        for pid in leftovers { kill(pid, SIGKILL) }
        if isMounted { Shell.run("/sbin/umount", ["-f", mountPoint.path], timeout: 20) }
    }

    /// After a crash or force-quit of the app, its share server and rclone keep running and
    /// Time Machine may still be backing up through them. Pulling the mount away under that
    /// damages the backup, so take the layers down in order first: Time Machine, the share
    /// server, then the backup disk.
    private func releaseBackup() {
        guard let backup = drive.backup, let image = paths.imageURL(for: drive) else { return }
        if let port = backup.sharePort {
            TimeMachine.letGo(port: port, share: ShareServer.shareName(port: port))
            ShareServer.stopLeftovers(port: port)
        }
        guard let volume = DiskImage.attachedVolume(of: image) else { return }
        do { try DiskImage.detach(volume, patience: 30) }
        catch { try? DiskImage.detach(volume, force: true, patience: 10) }
    }

    /// Unmount with the system's own tool while rclone is still serving, so the unmount can
    /// finish its writes. rclone is not asked to unmount: when it is told to stop it runs
    /// `diskutil umount force` on the folder, and diskutil, given a folder that is no longer
    /// a mount point, targets the volume the folder is on.
    /// rclone is stopped outright afterwards; what it had not uploaded is in its cache.
    /// Any unmount stalls while a program is held in a first access to the drive by macOS's
    /// unanswered "files on a network volume" question, hence the time limits.
    private func unmountDirectly() {
        guard isMounted else { return }
        Shell.run("/sbin/umount", [mountPoint.path], timeout: 5)
        if isMounted { Shell.run("/sbin/umount", ["-f", mountPoint.path], timeout: 20) }
    }

    /// Process ids of every rclone serving this mount point, whoever started it. `remote` is the
    /// drive's `remotePath`; the space after it in the match keeps "bucket" from matching a
    /// mount of "bucket/folder" and the other way round.
    public static func mountProcesses(remote: String, mountPoint: String) -> [Int32] {
        let listing = Shell.run("/bin/ps", ["-Axo", "pid=,command="]).output
        let wanted = "nfsmount HD:\(remote) \(mountPoint) "
        return listing.split(separator: "\n").compactMap { line in
            guard line.contains("rclone"), line.contains(wanted) else { return nil }
            return Int32(line.split(separator: " ").first ?? "")
        }
    }

    private static func freePort() -> Int {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, length) }
        }
        _ = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        return Int(UInt16(bigEndian: address.sin_port))
    }
}
