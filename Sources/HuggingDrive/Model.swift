import SwiftUI
import HuggingDriveCore

/// Everything the windows show, and the actions behind their buttons.
/// Problems become a quiet line of status text on the drive; nothing here raises an alert.
@MainActor
final class AppModel: ObservableObject {
    @Published var drives: [Drive] = []
    @Published var states: [String: DriveState] = [:]
    @Published var uploads: [String: UploadStatus] = [:]
    @Published var cacheFits: [String: CacheFit] = [:]     // cache limit each drive mounted with
    @Published var freeBytes: Int64?                      // free on this Mac at the last look
    private var drains: [String: DrainRate] = [:]
    @Published var preparing: [String: Preparation] = [:]
    @Published var preparingLeft: [String: TimeInterval] = [:]   // seconds, once there is a rate
    @Published var timeMachine = TimeMachineStatus()       // what Time Machine reports right now
    private var estimates: [String: RateEstimate] = [:]
    private var stopping: Set<String> = []                // drives whose backup is being stopped for a pause
    private var destinations: [String: String] = [:]      // Time Machine's ID for each drive's share
    private var askingTimeMachine = false
    @Published var notes: [String: String] = [:]          // per-drive status line for trouble
    @Published var backupVolumes: [String: URL] = [:]     // attached backup disks
    @Published var images: [String: Bool] = [:]           // drives that hold a backup image
    /// Drives whose share is in Time Machine, and drives with a saved recovery key. Both answers come from
    /// running a tool, so they are looked up in the background, never while the window is drawn.
    @Published var shareDestinations: Set<String> = []
    @Published var withRecoveryKey: Set<String> = []
    private var looking: Set<String> = []
    private var reopening: Set<String> = []               // drives whose backup disk is being opened again
    private var lastReopen: [String: Date] = [:]
    private var changes: [String: Int] = [:]              // counts state changes per drive
    @Published var busy: Set<String> = []                 // drives with a long action running
    @Published var quitting = false                       // the drives are being closed for good
    @Published var cacheOnVolume = false                  // the caches are on a volume of their own
    @Published var movingCache = false                    // from the click until the drives are back
    private var emptyingCache = false
    private var lastMoveTry: Date?
    private var moveTries = 0                             // of `finishCacheMove`, since the app opened
    @Published var cacheNote: String?
    @Published var selection: String?
    @Published var mountAtLogin = false

    let store: DriveStore
    private let endpoint: String?
    private var engines: [String: DriveEngine] = [:]
    private(set) var shares: [String: ShareServer] = [:]       // the share Time Machine connects to, per drive
    @Published var updateState: UpdateState = .none
    private var lastUpdateCheck: Date? {
        get { UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "lastUpdateCheck") }
    }
    @Published var retryAt: [String: Date] = [:]
    /// Drives whose failed backup waits for a faster connection (`BackupRetry.waitsForConnection`).
    @Published var slowConnection: Set<String> = []
    @Published var lastBackup: [String: Date] = [:]        // when Time Machine last finished a backup to the drive
    @Published var damaged: Set<String> = []              // Time Machine found the drive's backup damaged          // when a backup that did not finish goes again
    private var asked: Set<String> = []                   // drives someone (or the app) wants backed up now
    private var resuming: Set<String> = []                // drives whose backup a restart for an update stopped
    private var retries: [String: Int] = [:]              // starts since the last one that reached copying
    private var lastStart: [String: Date] = [:]
    private var seenRunning: [String: Date] = [:]         // when Time Machine was last seen backing up to the drive
    private var starting: Set<String> = []
    private var thinning = false
    /// Time Machine's record of each drive's destination as last read, for the log.
    private var lastRecords: [String: DestinationRecord] = [:]
    /// Backups asked for while the app was thinning local snapshots, with the reason for each.
    private var startAfterThinning: [String: String] = [:]
    private var lastThinned: Date?
    private var lastSnapshotLook: Date?                   // listing snapshots runs tmutil: once a minute at most
    private var timer: Timer?
    private var lastRefit: [String: Date] = [:]
    private var lowSince: Date?                           // when free space fell under the pause level
    private let loginItem: LoginItem
    private let firstSharePort: Int

    /// `endpoint` replaces Hugging Face's address with another S3 server (demo mode and tests).
    /// `firstSharePort` is where the search for a free port for a backup share begins.
    init(store: DriveStore = DriveStore(), endpoint: String? = nil, loginItem: LoginItem = LoginItem(),
         firstSharePort: Int = ShareServer.customaryPort) {
        self.firstSharePort = firstSharePort
        self.store = store
        self.loginItem = loginItem
        self.endpoint = endpoint
        drives = store.load()
        cacheOnVolume = CacheVolume.inUse(root: store.paths.root)
        selection = drives.first?.id
        mountAtLogin = loginItem.isEnabled
        // Backups stopped by a restart that finished an update go on by themselves.
        for var drive in drives where drive.backup?.resumeAfterRestart == true {
            asked.insert(drive.id)
            resuming.insert(drive.id)
            drive.backup?.resumeAfterRestart = nil
            update(drive)
        }
        for drive in drives where drive.mountAtLogin { mount(drive) }
        if Updater.commit() != nil {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(20))      // after the drives have started
                self?.checkForUpdates(manual: false)
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var rcloneInstalled: Bool { Shell.rclone != nil }
    func state(_ drive: Drive) -> DriveState { states[drive.id] ?? .stopped }
    func mountPoint(_ drive: Drive) -> URL { store.paths.mountPoint(for: drive) }

    /// One plain sentence about a drive, for the main window and the menu.
    func statusLine(_ drive: Drive) -> String {
        if let note = notes[drive.id] { return note }
        let state = state(drive)
        if state == .mounted, let pending = uploads[drive.id]?.pending, pending > 0 {
            return pending == 1 ? "Uploading 1 file" : "Uploading \(pending) files"
        }
        return state.label
    }

    func statusColor(_ drive: Drive) -> Color {
        if notes[drive.id] != nil { return .orange }
        switch state(drive) {
        case .mounted: return (uploads[drive.id]?.pending ?? 0) > 0 ? .orange : .green
        case .stopped: return Color(nsColor: .tertiaryLabelColor)
        default: return .orange
        }
    }

    // MARK: - Adding and removing

    /// Check the bucket and keys, then save the drive and mount it. Returns a message
    /// for the sheet when something is wrong, or nil when the drive was added.
    func addDrive(bucketText: String, accessKey: String, secretKey: String,
                  cacheLimitGB: Int, mountAtLogin: Bool) async -> String? {
        let parsed: (namespace: String, bucket: String, folder: String?)
        do { parsed = try Drive.parseBucketID(bucketText) }
        catch { return error.localizedDescription }
        guard rcloneInstalled else { return DriveError.rcloneNotInstalled.localizedDescription }
        let base = parsed.folder.map { String($0.split(separator: "/").last!) } ?? parsed.bucket
        let drive = Drive(name: uniqueName(base), namespace: parsed.namespace, bucket: parsed.bucket,
                          folder: parsed.folder,
                          cacheLimitGB: cacheLimitGB, mountAtLogin: mountAtLogin, endpoint: endpoint)
        if let problem = overlapProblem(drive) { return problem }
        let onHuggingFace = endpoint == nil
        let credentials = Credentials(accessKey: accessKey.trimmingCharacters(in: .whitespacesAndNewlines),
                                      secretKey: secretKey.trimmingCharacters(in: .whitespacesAndNewlines))
        if onHuggingFace, let mixUp = credentials.mixUpOnHuggingFace { return mixUp }
        let log = store.paths.logs.appendingPathComponent("add-drive.log")
        let problem: String? = await Task.detached {
            if onHuggingFace, Privacy.isPubliclyReadable(namespace: drive.namespace, bucket: drive.bucket) {
                return DriveError.bucketIsPublic(drive.bucketID).localizedDescription
            }
            do { return try DriveEngine.openProblem(drive, with: credentials, log: log) }
            catch { return error.localizedDescription }
        }.value
        if let problem { return problem }
        do {
            try store.saveCredentials(credentials, for: drive)
            drives.append(drive)
            try store.save(drives)
        } catch { return error.localizedDescription }
        selection = drive.id
        mount(drive)
        return nil
    }

    /// Two drives on this Mac over the same files (the same place, or one inside the other) would
    /// each keep and upload their own copies of them, so a new drive may not overlap one.
    private func overlapProblem(_ new: Drive) -> String? {
        guard let old = drives.first(where: { $0.overlaps(new) }) else { return nil }
        let reason = "Two drives over the same files would each keep and upload their own copies of them. Remove that drive first, or choose a folder outside it."
        if old.location.lowercased() == new.location.lowercased() {
            return new.folder == nil ? "That bucket is already one of your drives." : "That folder is already one of your drives."
        }
        if (old.folder?.count ?? 0) > (new.folder?.count ?? 0) {
            return "\(new.location) holds the drive \u{201C}\(old.name)\u{201D} (\(old.location)), which is already on this Mac. \(reason)"
        }
        return "\(new.location) is inside the drive \u{201C}\(old.name)\u{201D} (\(old.location)), which is already on this Mac. \(reason)"
    }

    private func uniqueName(_ base: String) -> String {
        var name = base, counter = 2
        while drives.contains(where: { $0.name == name }) { name = "\(base) \(counter)"; counter += 1 }
        return name
    }

    /// Forget a drive on this Mac. The bucket and everything in it stay on Hugging Face.
    func remove(_ drive: Drive) { remove([drive]) }

    /// Unmount the drives and forget them on this Mac. Their buckets are left as they are.
    func remove(_ gone: [Drive]) {
        let ids = Set(gone.map(\.id))
        for drive in gone {
            unmount(drive)
            store.deleteSecrets(for: drive)
        }
        drives.removeAll { ids.contains($0.id) }
        try? store.save(drives)
        if selection.map(ids.contains) ?? true { selection = drives.first?.id }
    }

    func update(_ drive: Drive) {
        guard let index = drives.firstIndex(where: { $0.id == drive.id }) else { return }
        drives[index] = drive
        try? store.save(drives)
    }

    // MARK: - Mounting

    func mount(_ drive: Drive) {
        notes[drive.id] = nil
        if engines[drive.id] == nil {
            guard let credentials = store.credentials(for: drive) else {
                notes[drive.id] = "Keys missing. Remove this drive and add it again."
                return
            }
            guard let engine = try? DriveEngine(drive: drive, credentials: credentials, paths: store.paths, keychain: store.keychain) else {
                notes[drive.id] = DriveError.rcloneNotInstalled.localizedDescription
                return
            }
            engine.onStateChange = { [weak self] state in
                Task { @MainActor in self?.stateChanged(drive.id, state) }
            }
            engines[drive.id] = engine
        }
        engines[drive.id]?.start()
    }

    func unmount(_ drive: Drive) {
        let engine = engines.removeValue(forKey: drive.id)
        let volume = backupVolumes.removeValue(forKey: drive.id)
        let share = shares.removeValue(forKey: drive.id)
        states[drive.id] = .stopped
        uploads[drive.id] = nil
        let log = paceLog
        Task.detached {
            if let share { Self.letGo(share, log: log) }
            share?.stop()
            if let volume { try? DiskImage.detach(volume) }
            engine?.stop()
        }
    }

    /// What stays free while both copies of the cache are there. Less than a backup needs: none runs
    /// for those minutes and the drives are away. With 25 GB the move could wait forever, as the
    /// cache shrinks only until 25 GB are free and its copy needs room beside that.
    private static let moveMarginBytes: Int64 = 10_000_000_000

    /// Why the caches cannot move to a volume of their own right now; nil when they can. The
    /// drives are taken down for it, so not during a backup or with anything left to upload, and
    /// both copies must fit for a while.
    static func cacheMoveProblem(backupRunning: Bool, pending: Int, cachedBytes: Int64, freeBytes: Int64) -> String? {
        if backupRunning { return "A Time Machine backup is running. Move the cache when it has ended." }
        if pending > 0 { return "Some files have not been uploaded yet. Move the cache once they are." }
        if freeBytes < cachedBytes + moveMarginBytes {
            let need = ByteCountFormatter.string(fromByteCount: cachedBytes + moveMarginBytes, countStyle: .file)
            return "Moving the cache needs \(need) free on this Mac for a few minutes."
        }
        return nil
    }

    /// Wait until the caches can move: backups to our drives are paused (see `pace`), none is started,
    /// and the cache shrinks by itself on a full disk. What still stands in the way after `seconds`,
    /// or nil.
    func waitToMoveCache(seconds: TimeInterval, freeBytes: @escaping @Sendable () -> Int64) async -> String? {
        let deadline = Date().addingTimeInterval(seconds)
        defer { emptyingCache = false }                   // the next refit gives the cache its limit back
        while true {
            let look = await Task.detached { (TimeMachine.progress().running, freeBytes()) }.value
            // A drive that has not told yet what it has to upload counts as having something.
            let pending = engines.keys.reduce(0) { $0 + (uploads[$1]?.pending ?? 1) }
            let cached = uploads.values.reduce(Int64(0)) { $0 + $1.cacheBytes }
            guard let problem = Self.cacheMoveProblem(backupRunning: look.0, pending: pending, cachedBytes: cached, freeBytes: look.1) else { return nil }
            if Date() >= deadline { return problem }
            // Only room is missing, and all is uploaded: have rclone empty the cache, which never
            // drops a file still to upload. Then hardly anything has to be there twice.
            if !look.0, pending == 0, !emptyingCache {
                emptyingCache = true
                PaceLog.write(to: paceLog, "the cache is emptied for its move: free \(look.1 / 1_000_000_000) GB, cached \(cached / 1_000_000_000) GB")
                for engine in engines.values { Task.detached { engine.setCacheLimit(bytes: 1_000_000) } }
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    /// Put the drives' caches on an encrypted volume of their own (`CacheVolume`). macOS asks for
    /// an administrator password at once, while someone is there to type it; the rest needs nobody.
    /// Backups pause and what waits is uploaded; then the drives are unmounted for the move and come
    /// back by themselves, also when it fails: then their caches are where they were.
    func moveCacheToVolume() async {
        guard !movingCache, !cacheOnVolume else { return }
        movingCache = true
        cacheNote = nil
        defer { movingCache = false }
        let paths = store.paths, keychain = store.keychain, all = drives, log = paceLog
        do {
            try await Task.detached {
                guard let container = CacheVolume.container(of: paths.root) else { throw DriveError.command("This Mac's disk could not be identified.") }
                let reserve = CacheVolume.reserveBytes(cacheLimitsGB: all.map(\.cacheLimitGB), freeBytes: DiskGuard.freeBytes(at: paths.caches))
                _ = try CacheVolume.make(container: container, root: paths.root, keychain: keychain, reserveBytes: reserve)
            }.value
        } catch {
            cacheNote = error.localizedDescription
            return
        }
        PaceLog.write(to: log, "cache volume ready; the cache moves once everything is uploaded")
        cacheNote = "The cache moves to its own volume once everything is uploaded. Backups are paused until then."
        // Asked on the volume, where its reserve counts as free.
        let place = CacheVolume.mountPoint(root: paths.root)
        if let problem = await waitToMoveCache(seconds: 2 * 3600, freeBytes: { DiskGuard.freeBytes(at: place) }) {
            PaceLog.write(to: log, "the cache has not moved: \(problem)")
            cacheNote = problem
            return
        }
        let running = drives.filter { engines[$0.id] != nil }
        let parts = takeOpen()
        for drive in running { states[drive.id] = .stopped; uploads[drive.id] = nil }
        cacheNote = await Task.detached { () -> String? in
            do {
                try Self.closeForMove(parts, log: log)
                guard let container = CacheVolume.container(of: paths.root) else { throw DriveError.command("This Mac's disk could not be identified.") }
                try CacheVolume.make(container: container, root: paths.root, keychain: keychain, reserveBytes: nil)
                    .take(all, paths: paths)
                return nil
            } catch {
                for part in parts { part.share?.stop(); part.engine?.stop() }
                return error.localizedDescription
            }
        }.value
        cacheOnVolume = CacheVolume.inUse(root: paths.root)
        PaceLog.write(to: log, cacheNote.map { "the cache has not moved: \($0)" } ?? "the cache is on its own volume")
        if !quitting { for drive in running { mount(drive) } }
    }

    /// Close the drives with nothing left to upload. Closing a backup disk writes to the drive once
    /// more (the encrypted disk's own books), so the drive stays until that is in the bucket too.
    nonisolated static func closeForMove(_ parts: [Open], log: URL) throws {
        for part in parts {
            if let share = part.share {
                guard letGo(share, log: log) else {
                    throw DriveError.command("Time Machine is still using the backup disk. Try again in a few minutes.")
                }
                share.stop()
            }
            if let volume = part.volume { try DiskImage.detach(volume) }
            guard part.engine?.waitUntilUploaded(seconds: 600) ?? true else {
                throw DriveError.command("Some files have not been uploaded yet. Move the cache once they are.")
            }
            part.engine?.stop()
        }
    }

    /// Go on with a move that was cut short, by a restart or by uploads that took too long.
    private func finishCacheMove() {
        guard !movingCache, !cacheOnVolume, !quitting, moveTries < 3,
              Date().timeIntervalSince(lastMoveTry ?? .distantPast) >= 600 else { return }
        lastMoveTry = Date()
        let root = store.paths.root
        Task {
            guard await Task.detached(operation: { CacheVolume.begun(root: root) }).value else { return }
            moveTries += 1
            await moveCacheToVolume()
        }
    }

    private var paceLog: URL { store.paths.logs.appendingPathComponent("backup-pace.log") }

    /// Have Time Machine close its disk on the share before the share stops, at full speed.
    @discardableResult
    nonisolated private static func letGo(_ share: ShareServer, log: URL) -> Bool {
        share.letPass(forGood: true)
        return TimeMachine.letGo(port: share.port, share: share.account) { PaceLog.write(to: log, $0) }
    }

    typealias Open = (share: ShareServer?, volume: URL?, engine: DriveEngine?)

    /// What is open of each drive, taken out of the model so that nothing else goes on with it.
    func takeOpen() -> [Open] {
        drives.map { (shares.removeValue(forKey: $0.id), backupVolumes.removeValue(forKey: $0.id), engines.removeValue(forKey: $0.id)) }
    }

    nonisolated private static func close(_ all: [Open], log: URL) {
        for open in all {
            // Order matters: Time Machine first, then the share, then the disk under it.
            if let share = open.share {
                letGo(share, log: log)
                share.stop()
            }
            if let volume = open.volume {
                do { try DiskImage.detach(volume, patience: 30) }
                catch { try? DiskImage.detach(volume, force: true, patience: 10) }
            }
            open.engine?.stop()
        }
    }

    /// Close everything for quitting. Time Machine can take a minute to let go of its disk; the
    /// window goes on meanwhile and says so (`quitting`).
    func takeDown() async {
        quitting = true
        let all = takeOpen(), log = paceLog
        await Task.detached { Self.close(all, log: log) }.value
    }

    /// The same for a signal (logout, shutdown, `kill`), where the app must be done on return.
    func unmountAll() { Self.close(takeOpen(), log: paceLog) }

    private func stateChanged(_ id: String, _ state: DriveState) {
        changes[id, default: 0] += 1
        guard state == .mounted, !quitting, let drive = drives.first(where: { $0.id == id }) else {
            states[id] = state
            return
        }
        // "Mounted" is shown once the drive has said whether it holds a backup image (or has
        // taken more than two seconds to say), so the window never shows the wrong offer.
        let change = changes[id]
        Task {
            if let found = await Self.exists(imagePath(drive), within: 2) { images[id] = found }
            guard changes[id] == change else { return }    // the state moved on meanwhile
            states[id] = .mounted
            giveDriveIcon(to: mountPoint(drive))
            if drive.backup != nil { attachBackup(drive, readOnly: Self.checkingBackup) }
        }
    }

    /// Put together as text: `appendingPathComponent` without `isDirectory` asks the disk whether the
    /// path is a folder, and with the drive not answering that held up the main thread, and with it
    /// the whole app, for 9 minutes (2027-01-01 18:30).
    private func imagePath(_ drive: Drive) -> String {
        let name = drive.backup?.imageName ?? BackupImage(volumeName: "", sizeGB: 0).imageName
        return mountPoint(drive).path + "/" + name
    }

    /// Whether a file exists, asked off the main thread; nil when the answer takes too long.
    nonisolated private static func exists(_ path: String, within seconds: TimeInterval) async -> Bool? {
        await withCheckedContinuation { continuation in
            let lock = NSLock()
            var answered = false
            func answer(_ value: Bool?) {
                lock.lock(); defer { lock.unlock() }
                if !answered { answered = true; continuation.resume(returning: value) }
            }
            DispatchQueue.global().async { answer(FileManager.default.fileExists(atPath: path)) }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { answer(nil) }
        }
    }

    /// Make a mounted volume show the gray drive icon in Finder and on the desktop, like
    /// other mounted drives. macOS keeps a volume's icon in the volume itself, so this
    /// writes `.VolumeIcon.icns` (and two small `._` files) once, at the top of the drive.
    func giveDriveIcon(to volume: URL) {
        let icon = DriveArtwork.image(pixels: 512)
        Task.detached {                                   // off the main thread: see imageExists
            guard !FileManager.default.fileExists(atPath: volume.appendingPathComponent(".VolumeIcon.icns").path) else { return }
            _ = NSWorkspace.shared.setIcon(icon, forFile: volume.path, options: [])
        }
    }

    private func refresh() {
        refreshTimeMachine()
        finishCacheMove()
        if Updater.commit() != nil, [.none, .upToDate, .confirmedUpToDate].contains(updateState),
           Date().timeIntervalSince(lastUpdateCheck ?? .distantPast) >= 24 * 3600 {
            checkForUpdates(manual: false)
        }
        for drive in drives {
            guard let engine = engines[drive.id] else { preparing[drive.id] = nil; continue }
            guard state(drive) == .mounted else {
                Task.detached {
                    let progress = engine.preparation()
                    await MainActor.run { self.notePreparation(drive.id, progress) }
                }
                continue
            }
            notePreparation(drive.id, nil)
            lookForImage(drive)
            reopenBackupIfLost(drive)
            let caches = store.paths.caches
            let share = shares[drive.id]
            // Each minute the cache limit is fitted again to the space free now (see refitCache).
            // Sooner while space is short: the cache can give some back.
            let short = (freeBytes ?? .max) < DiskGuard.cacheReserveBytes - 5_000_000_000
            let low = DiskGuard.pauseBelow(ownVolume: cacheOnVolume)
            let refit = !emptyingCache && Date().timeIntervalSince(lastRefit[drive.id] ?? .distantPast) >= (short ? 15 : 60)
            if refit { lastRefit[drive.id] = Date() }
            let backupRunning = timeMachine.running
            Task.detached {
                if refit { engine.refitCache(backupRunning: backupRunning) }
                let status = engine.uploadStatus()
                let free = DiskGuard.freeBytes(at: caches)
                // On a slow connection the share takes data no faster than it uploads (see WriteBrake).
                if let share, let unsent = status?.unsentBytes, let limitGB = engine.cacheFit?.limitGB {
                    let limit = engine.writeBacklogBytes ?? DriveEngine.writeBacklog(limitGB: limitGB)
                    // Not while a backup stops, whoever stopped it: Time Machine has 60 s for that.
                    if share.hold(unsentBytes: unsent, limitBytes: limit, lowSpace: free < low) != nil,
                       TimeMachine.isStopping() {
                        share.letPass()
                    }
                }
                let fit = engine.cacheFit
                await MainActor.run {
                    if self.cacheFits[drive.id] != fit { self.cacheFits[drive.id] = fit }
                    if self.freeBytes != free { self.freeBytes = free }
                    var status = status
                    if let unsent = status?.unsentBytes {
                        status?.bytesPerSecond = self.drains[drive.id, default: DrainRate()].sample(unsentBytes: unsent)
                    }
                    self.uploads[drive.id] = status
                    if let status {
                        self.pace(drive, unsentBytes: status.unsentBytes, freeBytes: free,
                                  limitBytes: fit?.limitBytes ?? Int64(drive.cacheLimitGB) * 1_000_000_000)
                    }
                    self.thinSnapshotsIfLow(freeBytes: free)
                }
            }
        }
    }

    /// Keep the files-checked count, and the time left at the rate seen since checking began.
    private func notePreparation(_ id: String, _ progress: Preparation?) {
        preparing[id] = progress
        guard let progress else { estimates[id] = nil; preparingLeft[id] = nil; return }
        let now = Date()
        var estimate = estimates[id] ?? RateEstimate(at: now, done: progress.checked)
        estimate.restartIfBehind(at: now, done: progress.checked)
        estimates[id] = estimate
        preparingLeft[id] = estimate.secondsRemaining(at: now, done: progress.checked, total: progress.total)
    }

    /// Ask Time Machine how its backup is going, while any drive holds backups.
    private func refreshTimeMachine() {
        let shares = drives.compactMap { drive in drive.backup?.sharePort.map { (drive.id, $0) } }
        guard !shares.isEmpty, !askingTimeMachine else { return }
        askingTimeMachine = true
        let known = destinations
        Task.detached {
            let status = TimeMachineStatus.current()
            var found = known
            for (id, port) in shares where found[id] == nil {
                found[id] = TimeMachine.destinationID(port: port, share: ShareServer.shareName(port: port))
            }
            let ids = found
            let joined = Set(shares.filter { TimeMachine.hasShareDestination(port: $0.1, share: ShareServer.shareName(port: $0.1)) }
                .map(\.0))
            var records: [String: DestinationRecord] = [:]
            if let data = try? Data(contentsOf: DestinationRecord.preferences) {
                for (id, destination) in ids {
                    records[id] = DestinationRecord(preferences: data, destinationID: destination)
                }
            }
            let read = records
            await MainActor.run {
                if self.timeMachine != status { self.timeMachine = status }
                if self.shareDestinations != joined { self.shareDestinations = joined }
                self.lastRecords = read
                self.destinations = ids
                self.askingTimeMachine = false
                for drive in self.drives where drive.backup?.sharePort != nil {
                    self.supervise(drive, record: read[drive.id], status: status, ourID: ids[drive.id])
                }
            }
        }
    }

    /// Paused by the app until uploads catch up (kept with the drive, so it survives a restart).
    func pausedForUploads(_ id: String) -> Bool {
        drives.first(where: { $0.id == id })?.backup?.pausedForUploads == true
    }

    private func setPaused(_ id: String, _ paused: Bool) {
        guard var drive = drives.first(where: { $0.id == id }), drive.backup != nil,
              (drive.backup?.pausedForUploads == true) != paused else { return }
        drive.backup?.pausedForUploads = paused ? true : nil
        update(drive)
    }

    /// Opened with `--check-backup`: the backup disk is opened read-only and not shared, so neither
    /// Time Machine nor the app can write to it while scripts/verify-backup-volume.sh reads it.
    private static let checkingBackup = CommandLine.arguments.contains("--check-backup")

    /// Start a backup to this drive once it can work: its share must take connections (it starts
    /// only after the backup disk is open; Time Machine was refused at 04:42 on 2026-12-10), and
    /// the image is read through first so a cold cache does not make Time Machine give up on it.
    func startBackup(_ drive: Drive, reason: String, looked: Bool = false) {
        guard !Self.checkingBackup, !movingCache else { return }
        guard let port = drive.backup?.sharePort, !starting.contains(drive.id) else { return }
        let log = store.paths.logs.appendingPathComponent("backup-pace.log")
        // The purge would remove the snapshot the new backup works from (see BackupRetry.next).
        if thinning {
            startAfterThinning[drive.id] = reason
            PaceLog.write(to: log, "start backup (\(reason)) waits: local snapshots are being thinned")
            return
        }
        // Each backup begins with the room back that the last one's snapshot held.
        if LocalSnapshots.looksBeforeStart(freeBytes: DiskGuard.freeBytes(at: store.paths.caches), looked: looked) {
            startAfterThinning[drive.id] = reason
            PaceLog.write(to: log, "start backup (\(reason)) waits: looking at the local snapshots first")
            thinSnapshotsIfLow(freeBytes: DiskGuard.freeBytes(at: store.paths.caches), beforeStart: true)
            return
        }
        PaceLog.write(to: log, BackupStartLog.line(reason: reason, record: lastRecords[drive.id], now: Date()))
        starting.insert(drive.id)
        lastStart[drive.id] = Date()
        let volume = backupVolumes[drive.id], id = drive.id
        Task {
            if let volume { await startShare(drive, on: volume) }
            let share = ShareServer.shareName(port: port)
            let started: Bool = await Task.detached {
                let deadline = Date().addingTimeInterval(60)
                while !ShareServer.accepts(port: port) && Date() < deadline { usleep(500_000) }
                guard ShareServer.accepts(port: port) else { return false }
                if let volume { TimeMachine.warm(backupFolder: volume.appendingPathComponent("TimeMachine", isDirectory: true)) }
                TimeMachine.startBackup(port: port, share: share)
                return true
            }.value
            starting.remove(id)
            if !started { notes[id] = Self.shareNote }
        }
    }

    /// Keep this drive's backup going without anyone pressing a button: when Time Machine's last
    /// attempt to it ended without finishing, and the app did not stop it on purpose, start it
    /// again after a wait that grows with each try.
    private func supervise(_ drive: Drive, record: DestinationRecord?, status: TimeMachineStatus, ourID: String?) {
        let id = drive.id
        if lastBackup[id] != record?.completed.last { lastBackup[id] = record?.completed.last }
        if status.running {
            if status.destinationID == ourID {
                seenRunning[id] = Date()
                resuming.remove(id)
                if notes[id] == Self.shareNote { notes[id] = nil }
                if status.phase == "Copying" { retries[id] = 0 }
            }
            retryAt[id] = nil
            slowConnection.remove(id)
            return
        }
        // A backup stopped by the restart into an update goes on once its disk is served again,
        // whatever Time Machine recorded of the stop (2026-12-16 23:51: nothing).
        if resuming.contains(id), !movingCache, state(drive) == .mounted, backupVolumes[id] != nil,
           BackupRetry.resumesAfterRestart(record: record, running: false, pausedByApp: pausedForUploads(id),
                                           thinning: thinning),
           Date() >= (lastStart[id] ?? .distantPast).addingTimeInterval(BackupRetry.delays[0]) {
            resuming.remove(id)
            retryAt[id] = nil
            startBackup(drive, reason: "after update")
            return
        }
        // Time Machine's list of attempts can lack the one that just failed (2026-12-16 16:31).
        guard let record = record?.including(attemptSeenRunning: seenRunning[id]) else { retryAt[id] = nil; return }
        if record.backupDamaged { damaged.insert(id) } else { damaged.remove(id) }
        if record.lastResult == 0 && !record.lastAttemptFailed { asked.remove(id); retries[id] = 0 }
        // The share starts once the backup disk is open, which on a cold cache takes over a
        // minute after the drive mounts (2026-12-10 08:02): wait for it before trying.
        guard state(drive) == .mounted, backupVolumes[id] != nil,
              let at = BackupRetry.next(record: record, running: false, pausedByApp: pausedForUploads(id),
                                        asked: asked.contains(id), retries: retries[id] ?? 0, thinning: thinning) else {
            retryAt[id] = nil
            return
        }
        // A start takes a moment to show up in Time Machine's record: do not start twice.
        let next = max(at, (lastStart[id] ?? .distantPast).addingTimeInterval(BackupRetry.delays[0]))
        retryAt[id] = next
        if Date() >= next, let status = uploads[id], let failedAt = seenRunning[id] ?? record.attempts.last,
           BackupRetry.waitsForConnection(unsentBytes: status.unsentBytes, bytesPerSecond: status.bytesPerSecond,
                                          failedAt: failedAt) {
            if slowConnection.insert(id).inserted {
                PaceLog.write(to: store.paths.logs.appendingPathComponent("backup-pace.log"),
                              "next backup waits for the connection: \(status.unsentBytes / 1_000_000) MB unsent, \(Int((status.bytesPerSecond ?? 0) / 1000)) kB/s")
            }
            return
        }
        slowConnection.remove(id)
        if Date() >= next, !movingCache {
            retries[id, default: 0] += 1
            startBackup(drive, reason: "retry \(retries[id] ?? 0)")
        }
    }

    /// Local snapshots hold on to every piece the cache has uploaded and deleted since they were
    /// taken; under 100 GB free, ask macOS to thin them, as it would itself only much later.
    /// Never while a Time Machine backup runs (any destination): thinning removes the oldest
    /// snapshots, and one of them can be that backup's reference snapshot (`LocalSnapshots`).
    private func thinSnapshotsIfLow(freeBytes: Int64, beforeStart: Bool = false) {
        guard !thinning, beforeStart || (starting.isEmpty && freeBytes < LocalSnapshots.thinBelowBytes
                  && Date().timeIntervalSince(lastSnapshotLook ?? .distantPast) >= 60),
              drives.contains(where: { $0.backup != nil }) else { return }
        thinning = true
        lastSnapshotLook = Date()
        let last = lastThinned
        let limit = Int64(drives.map(\.cacheLimitGB).max() ?? Drive.defaultCacheLimitGB) * 1_000_000_000
        let log = store.paths.logs.appendingPathComponent("backup-pace.log")
        Task.detached {
            let now = Date()
            // Asked right before thinning, not from the last refresh: a backup may have just started.
            let thinned = LocalSnapshots.clear(
                freeBytes: freeBytes, cacheLimitBytes: limit, lastThinned: last, now: now,
                waitForIdle: beforeStart ? 60 : 0,
                running: { TimeMachine.progress().running }, count: { LocalSnapshots.current().count },
                thin: { snapshots, bytes in
                    PaceLog.write(to: log, "thinning local snapshots: \(snapshots) present, free \(freeBytes / 1_000_000_000) GB, asking for \(bytes / 1_000_000_000) GB")
                    let done = LocalSnapshots.thin(bytes: bytes)
                    PaceLog.write(to: log, done ? "thinning ended" : "thinning ended, tmutil reported a failure")
                })
            await MainActor.run {
                if thinned { self.lastThinned = now }
                self.thinning = false
                let waiting = self.startAfterThinning
                self.startAfterThinning = [:]
                for drive in self.drives {
                    if let reason = waiting[drive.id] { self.startBackup(drive, reason: reason, looked: beforeStart || thinned) }
                }
            }
        }
    }

    /// Time Machine's report, when the backup it is running goes to this drive.
    func backupProgress(_ drive: Drive) -> TimeMachineStatus? {
        guard timeMachine.running, let id = destinations[drive.id], timeMachine.destinationID == id else { return nil }
        return timeMachine
    }

    private static let pausedNote = "Backup paused until uploads catch up"
    private static let lowSpaceNote = "Backup paused while this Mac is low on space"
    private static let shareNote = "The backup share did not start; trying again in a few minutes."

    /// Keep the drive's cache within its limit, data not yet uploaded included: pause this
    /// drive's Time Machine backup while the bucket catches up, and go on once it has. Also
    /// pause it while this Mac is low on space, before macOS purges the backup's snapshot.
    private func pace(_ drive: Drive, unsentBytes: Int64, freeBytes: Int64, limitBytes: Int64) {
        guard let port = drive.backup?.sharePort else { return }
        let share = ShareServer.shareName(port: port), id = drive.id
        let low = DiskGuard.pauseBelow(ownVolume: cacheOnVolume), enough = DiskGuard.resumeAt(ownVolume: cacheOnVolume)
        lowSince = freeBytes < low ? lowSince ?? Date() : nil
        let lowFor = lowSince.map { Date().timeIntervalSince($0) } ?? 0
        // Before the cache moves to its volume, a backup pauses as it does for uploads, and goes on after.
        if movingCache, !timeMachine.running { return }
        let decision = movingCache ? .pause
            : DiskGuard.pace(unsentBytes: unsentBytes, limitBytes: limitBytes,
                             freeBytes: freeBytes, paused: pausedForUploads(id), lowFor: lowFor, ownVolume: cacheOnVolume)
        // The pause did not stop backups at 13.8 GB free (2026-12-14 02:27) with nothing to say
        // why: write down each decision near the low-space levels, and what the stop found.
        let log = store.paths.logs.appendingPathComponent("backup-pace.log")
        if decision != .keep || freeBytes < enough {
            PaceLog.write(to: log, PaceLog.decisionLine(decision: decision, freeBytes: freeBytes,
                                                         unsentBytes: unsentBytes, limitBytes: limitBytes,
                                                         paused: pausedForUploads(id)))
        }
        switch decision {
        case .pause:
            let note = freeBytes < low ? Self.lowSpaceNote : Self.pausedNote
            // One stop at a time: this is decided every 3 s, and with the disk stuck each took a minute.
            guard !stopping.contains(id) else { return }
            stopping.insert(id)
            let known = destinations[id]
            Task.detached {
                defer { Task { @MainActor in self.stopping.remove(id) } }
                // Stop only a backup to this drive; other destinations are not ours to hold up.
                let running = TimeMachine.runningDestinationID()
                guard TimeMachine.isOurs(running: running, known: known,
                                         ask: { TimeMachine.destinationID(port: port, share: share) }) else {
                    PaceLog.write(to: log, "stop skipped: running \(running ?? "none"), ours \(known ?? "not known")")
                    return
                }
                TimeMachine.stopBackup()
                PaceLog.write(to: log, "stopbackup sent; Time Machine now: \(TimeMachine.runningDestinationID() == nil ? "idle" : "still running")")
                await MainActor.run {
                    self.setPaused(id, true)
                    self.notes[id] = note
                }
            }
        case .resume:
            setPaused(id, false)
            if notes[id] == Self.pausedNote || notes[id] == Self.lowSpaceNote { notes[id] = nil }
            asked.insert(id)
            startBackup(drive, reason: "resume after a pause")
        case .keep:
            break
        }
    }

    // MARK: - Time Machine

    /// Whether the drive holds a backup image, as last looked up. The window reads this while
    /// drawing, so it must not touch the drive: a drive can be slow to answer, and macOS holds a
    /// first access back until its "files on a network volume" question is answered.
    func imageExists(_ drive: Drive) -> Bool { images[drive.id] ?? false }

    private func lookForImage(_ drive: Drive) {
        guard !looking.contains(drive.id) else { return }   // one question at a time per drive
        looking.insert(drive.id)
        let path = imagePath(drive), store = store, hasKey = withRecoveryKey.contains(drive.id)
        Task.detached {
            let found = FileManager.default.fileExists(atPath: path)
            let key = hasKey || store.recoveryKey(for: drive) != nil
            await MainActor.run {
                if key, !self.withRecoveryKey.contains(drive.id) { self.withRecoveryKey.insert(drive.id) }
                self.looking.remove(drive.id)
                if self.images[drive.id] != found { self.images[drive.id] = found }
            }
        }
    }

    func recoveryKey(_ drive: Drive) -> String? { store.recoveryKey(for: drive) }
    func isTimeMachineDestination(_ drive: Drive) -> Bool { shareDestinations.contains(drive.id) }

    /// Start the share Time Machine backs up to, on the attached backup disk. The port is
    /// chosen once and kept, because it is part of the destination Time Machine remembers.
    /// Returns a message when it could not start.
    @discardableResult
    func startShare(_ drive: Drive, on volume: URL) async -> String? {
        guard !Self.checkingBackup else { return "Backups are off while the backup disk is checked." }
        if shares[drive.id]?.isRunning == true { return nil }
        if shares[drive.id]?.programReplaced == true {
            PaceLog.write(to: store.paths.logs.appendingPathComponent("backup-pace.log"),
                          "share starts again: the Samba it ran from was replaced on disk")
        }
        guard ShareServer.isInstalled else { return "Samba is not installed (brew install samba)" }
        guard var current = drives.first(where: { $0.id == drive.id }), current.backup != nil else { return "Set up the backup disk first." }
        // A new password under a name macOS has already signed in with would be refused (see
        // ShareServer.account), so a lost password also means a new port and so a new name.
        if store.keychain.get("\(drive.id).share-password") == nil { current.backup?.sharePort = nil }
        if current.backup?.sharePort == nil {
            let taken = Set(drives.compactMap { $0.backup?.sharePort })
            var port = ShareServer.freePort(from: firstSharePort)
            while taken.contains(port) { port = ShareServer.freePort(from: port + 1) }
            current.backup?.sharePort = port
            update(current)
        }
        let port = current.backup!.sharePort!
        let account = "\(drive.id).share-password"
        let password = store.keychain.get(account) ?? ShareServer.generatePassword()
        try? store.keychain.set(password, for: account)
        let folder = volume.appendingPathComponent("TimeMachine", isDirectory: true)
        let logs = store.paths.logs.appendingPathComponent(ShareServer.shareName(port: port))
        let result: Result<ShareServer, Error> = await Task.detached {
            Result {
                let server = try ShareServer(folder: folder, port: port, password: password, logs: logs)
                try server.start()
                return server
            }
        }.value
        switch result {
        case .success(let server): shares[drive.id] = server; return nil
        case .failure(let error): notes[drive.id] = error.localizedDescription; return error.localizedDescription
        }
    }

    /// Create the encrypted disk in the bucket (or reuse the one there), attach it, and
    /// save its key. Returns the attached volume, or a message for the sheet.
    func prepareBackupDisk(_ drive: Drive, sizeGB: Int, recoveryKey: String) async -> Result<URL, DriveError> {
        guard state(drive) == .mounted else { return .failure(.command("Mount the drive first.")) }
        var updated = drive
        updated.backup = BackupImage(volumeName: "\(drive.name) Backup", sizeGB: sizeGB)
        let image = store.paths.imageURL(for: updated)!
        let volumeName = updated.backup!.volumeName
        let result: Result<URL, Error> = await Task.detached {
            Result {
                if !FileManager.default.fileExists(atPath: image.path) {
                    try DiskImage.create(at: image, sizeGB: sizeGB, volumeName: volumeName, password: recoveryKey)
                }
                return try DiskImage.attachedVolume(of: image) ?? DiskImage.attach(image, password: recoveryKey, hidden: true)
            }
        }.value
        switch result {
        case .failure(let error): return .failure(.command(error.localizedDescription))
        case .success(let volume):
            images[drive.id] = true
            try? store.saveRecoveryKey(recoveryKey, for: updated)
            update(updated)
            backupVolumes[drive.id] = volume
            if let problem = await startShare(updated, on: volume) { return .failure(.command(problem)) }
            return .success(volume)
        }
    }

    enum BackupSetup: Equatable {
        case done
        case problem(String)
        /// The disk (named) is ready, but this app needs Full Disk Access before macOS
        /// lets it hand the disk to Time Machine.
        case needsFullDiskAccess(String)
    }

    /// macOS lets `tmutil setdestination` run only for apps with Full Disk Access. There is
    /// no call that reports it, so this tries two places only such an app can read.
    var hasFullDiskAccess: Bool {
        if (try? FileHandle(forReadingFrom: URL(fileURLWithPath: "/Library/Application Support/com.apple.TCC/TCC.db"))) != nil {
            return true
        }
        let safari = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Safari").path
        return (try? FileManager.default.contentsOfDirectory(atPath: safari)) != nil
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    static let fullDiskAccessMessage = TimeMachine.needsFullDiskAccess

    /// The whole Time Machine setup: prepare the disk, then add it as a destination.
    /// Time Machine's own settings do not list a disk like this one; only `tmutil` can
    /// add it, and macOS allows that only from an app with Full Disk Access.
    func setUpBackup(_ drive: Drive, sizeGB: Int, recoveryKey: String) async -> BackupSetup {
        busy.insert(drive.id)
        defer { busy.remove(drive.id) }
        switch await prepareBackupDisk(drive, sizeGB: sizeGB, recoveryKey: recoveryKey) {
        case .failure(let error): return .problem(error.localizedDescription)
        case .success(let volume):
            guard hasFullDiskAccess else {
                openFullDiskAccessSettings()
                return .needsFullDiskAccess(volume.lastPathComponent)
            }
            if let problem = await addToTimeMachine(drive) { return .problem(problem) }
            return .done
        }
    }

    /// Add the drive's backup share to Time Machine. Nil when it is a destination afterwards.
    func addToTimeMachine(_ drive: Drive) async -> String? {
        guard let volume = backupVolumes[drive.id] else { return "Mount the drive first." }
        if let problem = await startShare(drive, on: volume) { return problem }
        guard let server = shares[drive.id],
              let password = store.keychain.get("\(drive.id).share-password") else { return "The backup share is not running." }
        let port = server.port, share = server.share, user = server.account
        if TimeMachine.hasShareDestination(port: port, share: share) { return nil }
        guard hasFullDiskAccess else {
            openFullDiskAccessSettings()
            return Self.fullDiskAccessMessage
        }
        let failure: String? = await Task.detached {
            do { try TimeMachine.addShareDestination(user: user, password: password, port: port, share: share); return nil }
            catch { return error.localizedDescription }
        }.value
        if let failure { return failure }
        return TimeMachine.hasShareDestination(port: port, share: share)
            ? nil : "The backup was not added. Try again and enter your password when macOS asks."
    }

    /// How long to wait before trying again to open a backup disk that did not open.
    static let reopenInterval: TimeInterval = 15

    /// The backup disk dies when the drive under it does (rclone crashed or was killed): its
    /// volume goes, and the share serves a folder that is not there. Time Machine then fails
    /// every backup with "target volume not mounted" (2026-12-15 08:36). Once the drive is back,
    /// open the disk again and serve it again. Called every few seconds for a mounted drive.
    private func reopenBackupIfLost(_ drive: Drive) {
        let id = drive.id
        guard drive.backup != nil, !reopening.contains(id), let image = store.paths.imageURL(for: drive) else { return }
        let recorded = backupVolumes[id]
        // Nothing recorded: only ours to retry if an earlier reopen did not get the disk open.
        guard recorded != nil || lastReopen[id] != nil else { return }
        if recorded == nil, Date().timeIntervalSince(lastReopen[id] ?? .distantPast) < Self.reopenInterval { return }
        reopening.insert(id)
        let share = shares[id]
        Task.detached {
            if let recorded, DriveEngine.isMountPoint(recorded.path) {
                await MainActor.run { _ = self.reopening.remove(id) }
                return
            }
            share?.stop()
            DiskImage.detachDead(of: image)
            await MainActor.run {
                if self.shares[id] === share { self.shares[id] = nil }
                self.backupVolumes[id] = nil
                self.lastReopen[id] = Date()
                self.reopening.remove(id)
                self.attachBackup(drive, readOnly: Self.checkingBackup)
            }
        }
    }

    /// Attach the backup disk: read-write for backing up, read-only for restoring.
    func attachBackup(_ drive: Drive, readOnly: Bool, key: String? = nil) {
        guard backupVolumes[drive.id] == nil, let password = key ?? store.recoveryKey(for: drive) else { return }
        var known = drive
        if known.backup == nil { known.backup = BackupImage(volumeName: "\(drive.name) Backup", sizeGB: 0) }
        let image = store.paths.imageURL(for: known)!
        Task.detached {
            var found = DiskImage.attachedVolume(of: image)
            if found == nil {
                // An attachment left without its volume (see reopenBackupIfLost) is in the way.
                DiskImage.detachDead(of: image)
                found = try? DiskImage.attach(image, password: password, readOnly: readOnly, hidden: !readOnly)
            }
            let volume = found
            if let volume, !readOnly { await self.startShare(known, on: volume) }
            await MainActor.run {
                if let volume {
                    self.backupVolumes[drive.id] = volume
                    self.lastReopen[drive.id] = nil
                    if key != nil {                       // restoring on a Mac that did not have the key
                        try? self.store.saveRecoveryKey(password, for: known)
                        self.update(known)
                    }
                } else {
                    self.notes[drive.id] = "The backup disk did not open. Check the recovery key."
                }
            }
        }
    }

    /// Open the Time Machine backups kept on the backup disk, read-only, and show them in
    /// Finder. Nil when they opened; otherwise a message.
    func openBackups(_ drive: Drive) async -> String? {
        guard let volume = backupVolumes[drive.id] else { return "Open the backup disk first." }
        let outcome: Result<[URL], Error> = await Task.detached {
            Result { try DiskImage.backupBundles(in: volume.appendingPathComponent("TimeMachine", isDirectory: true)).map {
                try DiskImage.attachedVolume(of: $0) ?? DiskImage.attach($0, password: "", readOnly: true)
            } }
        }.value
        switch outcome {
        case .failure: return "The backups are in use. If this Mac is backing up to them, use Time Machine's own browser."
        case .success(let volumes):
            guard !volumes.isEmpty else { return "No Time Machine backup has been made to this drive yet." }
            volumes.forEach { NSWorkspace.shared.open($0) }
            return nil
        }
    }

    /// Back up to this drive now (not to whichever disk Time Machine would pick next).
    func backUpNow(_ drive: Drive) {
        guard drive.backup?.sharePort != nil else { return }
        asked.insert(drive.id)
        retries[drive.id] = 0
        startBackup(drive, reason: "Back Up Now")
    }

    // MARK: - Updates

    enum UpdateState: Equatable {
        case none, checking, upToDate
        case confirmedUpToDate                // up to date, after someone asked
        case available(behindBy: Int)
        case building(Updater.BuildProgress)
        case ready(URL)                       // built; restarting into it
        case failed(String)
    }

    /// Ask GitHub whether a newer version exists. At launch, once a day, and from "Check for Updates…".
    func checkForUpdates(manual: Bool) {
        guard updateState != .checking else { return }
        if case .building = updateState { return }
        if case .ready = updateState { return }
        guard let commit = Updater.commit() else {
            if manual { updateState = .failed("This copy was not built by the installer, so it cannot tell its version.") }
            return
        }
        let before = updateState
        updateState = .checking
        Task {
            let answer = await Updater.check(commit: commit)
            lastUpdateCheck = Date()
            switch answer {
            case .upToDate: updateState = manual ? .confirmedUpToDate : .upToDate
            case .available(let behind, _): updateState = .available(behindBy: behind)
            case .unknown(let reason): updateState = manual ? .failed(reason) : (before == .checking ? .none : before)
            }
        }
    }

    /// Fetch and build the new version beside the running app; drives and backups carry on.
    func installUpdate() {
        guard case .available = updateState, let source = Updater.source() else {
            if Updater.source() == nil { updateState = .failed("This copy does not know where its source is; run the installer again.") }
            return
        }
        updateState = .building(Updater.BuildProgress())
        let log = store.paths.logs.appendingPathComponent("update.log")
        Task {
            let result = await Task.detached {
                Updater.build(source: source, log: log) { progress in
                    Task { @MainActor in
                        if case .building = self.updateState { self.updateState = .building(progress) }
                    }
                }
            }.value
            switch result {
            case .success(let app):
                updateState = .ready(app)
                try? await Task.sleep(for: .seconds(1))       // the full bar, then the restart
                restartToFinishUpdate()
            case .failure(let error): updateState = .failed(error.localizedDescription)
            }
        }
    }

    /// Restart into the new version. A backup that runs to one of the drives is stopped cleanly
    /// as the app quits (see unmountAll) and started again once the drive is back.
    func restartToFinishUpdate() {
        guard case .ready(let built) = updateState, Bundle.main.bundleURL.pathExtension == "app" else { return }
        for var drive in drives where drive.backup != nil {
            if let id = destinations[drive.id], timeMachine.running, timeMachine.destinationID == id {
                drive.backup?.resumeAfterRestart = true
                update(drive)
            }
        }
        let installed = Bundle.main.bundleURL
        guard Updater.launchFinisher(pid: getpid(), built: built, installed: installed,
                                     relaunch: ["/usr/bin/open", installed.path],
                                     folder: store.paths.logs) else {
            updateState = .failed("Could not start the update.")
            return
        }
        updateState = .none
        NSApp.terminate(nil)
    }

    /// Quitting with an update built but not yet in place: put it in place, without reopening.
    func finishUpdateOnQuit() {
        guard case .ready(let built) = updateState, Bundle.main.bundleURL.pathExtension == "app" else { return }
        Updater.launchFinisher(pid: getpid(), built: built, installed: Bundle.main.bundleURL, relaunch: [],
                               folder: store.paths.logs)
    }

    // MARK: - Login

    func setMountAtLogin(_ on: Bool) {
        if on, Bundle.main.bundleURL.pathExtension == "app" {
            try? loginItem.enable(appBundle: Bundle.main.bundleURL)
        } else {
            loginItem.disable()
        }
        mountAtLogin = loginItem.isEnabled
    }
}
