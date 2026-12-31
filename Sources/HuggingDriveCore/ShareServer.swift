import Foundation

/// A private file-sharing server (Samba) on this Mac that Time Machine backs up to.
///
/// Time Machine accepts only a real disk or a network share, not a disk image, and it
/// needs a filesystem where an open file can be renamed or deleted, which a mounted bucket
/// is not. So the share's folder sits on the attached backup disk (a disk image whose
/// pieces are stored in the bucket), and Time Machine reaches it at 127.0.0.1.
/// The server runs as the logged-in user and accepts connections from this Mac only.
public final class ShareServer {
    public let folder: URL            // what is shared
    public let directory: URL         // the server's own files (settings, state, log)
    public let logs: URL              // its log, kept when the server starts again
    public let port: Int
    public let user: String
    public var share: String { Self.shareName(port: port) }
    /// The name Time Machine signs in with. macOS remembers a sign-in under "name at address"
    /// without the port, and keeps using it without looking in the keychain again; a second
    /// share, or a new password, under the same name is then refused as a wrong password.
    /// So each share has its own name, which the server maps to the logged-in user.
    public var account: String { share }
    /// Running, and from a program that is still on disk. A Samba that Homebrew has upgraded
    /// under the running server keeps listening but refuses every new connection, because each
    /// connection's process loads its modules from the removed version's folder (2026-12-18:
    /// no backup for 26 h, "Error loading module ... time_audit.dylib"). Such a server counts
    /// as down, so that the next start replaces it.
    public var isRunning: Bool { process?.isRunning == true && !programReplaced }
    /// The file the running server was started from, with links followed (Homebrew's
    /// `sbin/samba-dot-org-smbd` is a link into `Cellar/samba/<version>`).
    public private(set) var startedFrom: String?
    public var programReplaced: Bool { startedFrom.map(Self.programGone) ?? false }
    public static func realProgram(of path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }
    public static func programGone(_ realPath: String) -> Bool { !FileManager.default.fileExists(atPath: realPath) }
    /// How much the server writes to its log (1 is quiet; 3 shows each sign-in and file opened).
    public var logLevel = 1
    /// File operations that take longer than this are written to the log, with the file they were on.
    /// macOS drops a share that does not answer within 30 s, so 5 s shows a stall well before that.
    public static let defaultSlowOperationMilliseconds = 5000
    public var slowOperationMilliseconds = ShareServer.defaultSlowOperationMilliseconds

    private let password: String
    private let smbd: String
    private let pdbedit: String
    private var process: Process?
    /// Samba itself listens on a private port; Time Machine's port is the relay's, which slows
    /// what the Mac writes while the upload queue is long (see WriteBrake).
    private var relay: ShareRelay?
    public private(set) var privatePort: Int

    /// One share name per port, so two drives' logins never collide in the keychain.
    public static func shareName(port: Int) -> String { "hd\(port)" }

    public static var smbdPath: String? {
        ["/opt/homebrew/sbin/samba-dot-org-smbd", "/usr/local/sbin/samba-dot-org-smbd",
         "/opt/homebrew/sbin/smbd", "/usr/local/sbin/smbd"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    public static var isInstalled: Bool { smbdPath != nil && Shell.find("pdbedit") != nil }

    /// The server's own folder holds Unix sockets, whose full path must stay under about
    /// 100 characters, or the server exits without a word. So it lives in the short per-user
    /// temporary folder, not under Application Support.
    public static func directory(port: Int) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("hd\(port)")
    }

    public init(folder: URL, port: Int, password: String, user: String = NSUserName(), directory: URL? = nil,
                logs: URL? = nil) throws {
        let directory = directory ?? Self.directory(port: port)
        guard let smbd = Self.smbdPath, let pdbedit = Shell.find("pdbedit") else {
            throw DriveError.command("Samba is not installed (brew install samba)")
        }
        self.folder = folder; self.directory = directory; self.port = port; privatePort = port
        self.logs = logs ?? directory
        self.password = password; self.user = user; self.smbd = smbd; self.pdbedit = pdbedit
    }

    /// What the Mac may have on the way to the share without an answer: 128 credits of 64 KB = 8 MB,
    /// in writes of 1 MB at most. Samba's defaults (8192 credits, 8 MB writes) let the Mac send
    /// far more than the socket holds while smbd waits on a slow file call and reads nothing; the
    /// Mac's send then times out after 5 s partway through a write, smbd loses its place in the
    /// stream ("ignore NBT[..] msg") and the Mac drops the session 45 s later (Time Machine RESULT
    /// 26, 2026-12-18 01:31 and 2026-12-20 00:56). scripts/smb-stress.py reproduces it; either limit
    /// alone was not enough there.
    public static let maxCredits = 128
    public static let maxWriteBytes = 1_048_576
    /// The receive buffer of a connection to the share. Left to itself, macOS sizes it by the speed
    /// (1.3 MB on the live share, 4 MB at most), so the 8 MB above did not fit and the fault came
    /// back on 2026-12-25 (05:39, 06:20). In smb-stress.py with 9 s stalls the connection broke in
    /// 4 of 7 runs at 1.3 MB and in none of 5 at 7 MB (macOS allows 8 MB, its own share included).
    public static let receiveBufferBytes = 7_340_032

    var configuration: String {
        let d = directory.path
        return """
        [global]
          smb ports = \(privatePort)
          bind interfaces only = yes
          interfaces = lo0
          hosts allow = 127.0.0.1 ::1
          hosts deny = ALL
          private dir = \(d)/private
          state directory = \(d)/state
          lock directory = \(d)/lock
          pid directory = \(d)/pid
          cache directory = \(d)/cache
          ncalrpc dir = \(d)/rpc
          log file = \(logs.path)/log
          max log size = 20000
          log level = \(logLevel)
          security = user
          username map = \(d)/usermap
          map to guest = never
          server role = standalone server
          server min protocol = SMB3
          smb2 max credits = \(Self.maxCredits)
          smb2 max write = \(Self.maxWriteBytes)
          socket options = TCP_NODELAY SO_RCVBUF=\(Self.receiveBufferBytes)
          vfs objects = catia fruit streams_xattr time_audit
          time_audit:timeout = \(slowOperationMilliseconds)
          fruit:metadata = stream
          fruit:model = MacSamba
          fruit:aapl = yes
          ea support = yes
          nt acl support = no
          store dos attributes = no
          map archive = no
          map readonly = no
          disable spoolss = yes
          load printers = no
        [\(share)]
          path = \(folder.path)
          read only = no
          valid users = \(user)
          force user = \(user)
          fruit:time machine = yes

        """
    }

    /// Start the server and wait until it accepts connections.
    public func start() throws {
        stop()
        stopLeftovers()
        let manager = FileManager.default
        try? manager.removeItem(at: directory)             // a fresh login database every start
        for name in ["private", "state", "lock", "pid", "cache", "rpc"] {
            try manager.createDirectory(at: directory.appendingPathComponent(name), withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
        }
        try manager.createDirectory(at: logs, withIntermediateDirectories: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let conf = directory.appendingPathComponent("smb.conf")
        privatePort = Self.freePort(from: port < 45_000 ? port + 20_000 : port - 20_000)
        try configuration.write(to: conf, atomically: true, encoding: .utf8)
        try "\(user) = \(account)\n".write(to: directory.appendingPathComponent("usermap"), atomically: true, encoding: .utf8)
        let added = Shell.run(pdbedit, ["-s", conf.path, "-a", "-t", "-u", user], input: "\(password)\n\(password)\n")
        guard added.succeeded else { throw DriveError.command("Could not set up the backup share's login.") }

        // Another program on the port would receive Time Machine's sign-in instead of this server.
        guard !Self.accepts(port: port) else {
            throw DriveError.command("Port \(port) on this Mac is in use by another program, so the backup share cannot start.")
        }
        let launch = Process()
        launch.executableURL = URL(fileURLWithPath: smbd)
        launch.arguments = ["-s", conf.path, "-F", "--no-process-group", "-l", logs.path]
        launch.standardInput = FileHandle.nullDevice
        launch.standardOutput = FileHandle.nullDevice
        launch.standardError = FileHandle.nullDevice
        try launch.run()
        process = launch
        startedFrom = Self.realProgram(of: smbd)
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if !launch.isRunning { break }
            if Self.listens(pid: launch.processIdentifier, port: privatePort) {
                do {
                    relay = try ShareRelay(port: port, target: privatePort, receiveBuffer: Self.receiveBufferBytes,
                                           flush: { [folder] in Self.flushDisk(of: folder) })
                } catch { stop(); throw error }
                return
            }
            usleep(200_000)
        }
        stop()
        throw DriveError.command("The backup share did not start. See \(logs.path).")
    }

    /// Put everything already handed to the disk that `folder` is on, on that disk. For the backup disk
    /// this asks rclone too: its image is on the drive, and the NFS server answers when it is stored.
    static func flushDisk(of folder: URL) -> Bool {
        let descriptor = Darwin.open(folder.path, O_RDONLY)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        return fcntl(descriptor, F_FULLFSYNC) == 0
    }

    /// Slow what the Mac writes to the share to fit what waits to upload, against rclone's write
    /// limit. Call every few seconds; returns the bytes a second allowed now, nil for no limit.
    /// `lowSpace`: this Mac is short of space, so take as little as the connection stands.
    @discardableResult
    public func hold(unsentBytes: Int64, limitBytes: Int64, lowSpace: Bool = false) -> Double? {
        relay?.hold(unsent: unsentBytes, limit: limitBytes, lowSpace: lowSpace)
    }

    /// Stop slowing the Mac: a backup is stopping, and Time Machine has 60 s for its last writes. They
    /// go to the cache, which has room for them (`WriteBrake.slowestAt`). The next `hold` slows again,
    /// unless `forGood`: the share is about to be stopped.
    public func letPass(forGood: Bool = false) { relay?.letPass(forGood: forGood) }

    public func stop() {
        relay?.stop()
        relay = nil
        guard let process else { return }
        self.process = nil
        startedFrom = nil
        guard process.isRunning else { return }
        process.terminate()
        let deadline = Date().addingTimeInterval(10)
        while process.isRunning && Date() < deadline { usleep(100_000) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }

    /// A server left by an app that was force-quit still holds the port. Stop it.
    private func stopLeftovers() { Self.stopLeftovers(port: port, directory: directory) }

    /// Stop any share server still running from an earlier run of the app on this port.
    public static func stopLeftovers(port: Int, directory: URL? = nil) {
        let directory = directory ?? Self.directory(port: port)
        let conf = directory.appendingPathComponent("smb.conf").path
        // Its private port is not known here, so wait for the processes themselves to end.
        func running() -> [Int32] {
            Shell.run("/bin/ps", ["-Axo", "pid=,command="]).output.split(separator: "\n")
                .filter { $0.contains("smbd") && $0.contains("-s \(conf) ") }
                .compactMap { Int32($0.split(separator: " ").first ?? "") }
        }
        for pid in running() { kill(pid, SIGTERM) }
        let deadline = Date().addingTimeInterval(8)
        while !running().isEmpty && Date() < deadline { usleep(200_000) }
    }

    /// True when the process `pid` itself is the one listening on `port`. A port that merely
    /// answers could belong to some other program.
    static func listens(pid: Int32, port: Int) -> Bool {
        Shell.run("/usr/sbin/lsof", ["-a", "-nP", "-p", "\(pid)", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"])
            .output.split(separator: "\n").contains { Int32($0) == pid }
    }

    /// True when something on this Mac accepts connections on `port`.
    public static func accepts(port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = in_port_t(port).bigEndian
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0
            }
        }
    }

    /// A port nothing is using, starting from the customary one for this app.
    public static let customaryPort = 4455
    public static func freePort(from first: Int = customaryPort) -> Int {
        (first..<(first + 200)).first { !accepts(port: $0) } ?? first
    }

    /// A password of letters and digits only, so it can sit in an address unescaped.
    public static func generatePassword() -> String {
        let letters = Array("abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var generator = SystemRandomNumberGenerator()
        return String((0..<28).map { _ in letters.randomElement(using: &generator)! })
    }
}
