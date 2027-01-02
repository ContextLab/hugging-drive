import SwiftUI
import HuggingDriveCore

struct StatusDot: View {
    var color: Color
    var size: CGFloat = 8
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08)))
    }
}

// MARK: - Main window

struct MainWindow: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    // `--show-add` opens the sheet at launch (used for the README screenshots).
    @State private var adding = CommandLine.arguments.contains("--show-add")
    @State private var editing = false
    @State private var marked: Set<String> = []          // drives ticked while editing
    @State private var removing: [Drive] = []            // drives waiting for the confirmation

    var body: some View {
        NavigationSplitView {
            List(model.drives, selection: $model.selection) { drive in
                HStack(spacing: 10) {
                    if editing {
                        Toggle("", isOn: Binding(
                            get: { marked.contains(drive.id) },
                            set: { on in if on { marked.insert(drive.id) } else { marked.remove(drive.id) } }))
                            .toggleStyle(.checkbox).labelsHidden()
                            .accessibilityLabel("Select \(drive.name)")
                    }
                    DriveIcon(size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(drive.name).font(.system(size: 13.5, weight: .semibold))
                        HStack(spacing: 6) {
                            StatusDot(color: model.statusColor(drive))
                            Text(model.statusLine(drive)).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 4)
                .tag(drive.id)
            }
            .listStyle(.sidebar)
            .safeAreaInset(edge: .bottom, spacing: 0) { sidebarBar }
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            // The detail states the room it needs. Without it the window could be narrower than
            // sidebar plus detail, and the sidebar slid under the window's left edge.
            VStack(spacing: 0) {
                if model.quitting {
                    Card {
                        HStack(spacing: 12) {
                            ProgressView().controlSize(.small)
                            Text("Closing the drives before quitting. Time Machine can take about a minute to let go of its disk.")
                                .font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 28).padding(.top, 24)
                }
                if UpdateCard.content(model.updateState) != nil {
                    UpdateCard().padding(.horizontal, 28).padding(.top, 24)
                }
                if let drive = model.drives.first(where: { $0.id == model.selection }) {
                    DriveDetail(drive: drive)
                } else {
                    EmptyState(adding: $adding)
                }
            }
            .frame(minWidth: 560)
        }
        .navigationTitle("Hugging Drive")
        .sheet(isPresented: $adding) { AddDriveSheet() }
        // `--show-about` opens the About window at launch (for screenshots).
        .onAppear {
            let arguments = CommandLine.arguments
            if arguments.contains("--show-about") { openWindow(id: "about") }
            // `--show-update` and `--show-updating` show the update card's steps (for screenshots).
            if arguments.contains("--show-update") { model.updateState = .available(behindBy: 3) }
            if arguments.contains("--show-updating") {
                model.updateState = .building(Updater.BuildProgress().after("==> Compiling").after("[52/80] Compiling"))
            }
        }
        .confirmationDialog(removalTitle, isPresented: Binding(
            get: { !removing.isEmpty }, set: { if !$0 { removing = [] } })) {
            Button(removing.count == 1 ? "Remove Drive" : "Remove \(removing.count) Drives", role: .destructive) {
                model.remove(removing)
                marked.subtract(removing.map(\.id))
                removing = []
                if model.drives.isEmpty { editing = false }
            }
        } message: {
            Text((removing.count == 1 ? "" : removing.map(\.name).joined(separator: ", ") + "\n\n")
                 + "The buckets and everything in them stay on Hugging Face. The saved keys and recovery keys are deleted from this Mac's keychain, so keep your copies of the recovery keys.")
        }
        .frame(minWidth: 800, minHeight: 500)
    }

    private var removalTitle: String {
        removing.count == 1 ? "Remove \(removing[0].name) from this Mac?" : "Remove \(removing.count) drives from this Mac?"
    }

    /// Add and remove at the foot of the sidebar; Edit ticks several drives to remove at once.
    private var sidebarBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 2) {
                if editing {
                    Button(marked.count == model.drives.count ? "Select None" : "Select All") {
                        marked = marked.count == model.drives.count ? [] : Set(model.drives.map(\.id))
                    }
                    .buttonStyle(.borderless)
                    Spacer()
                    Button("Remove\(marked.isEmpty ? "" : " \(marked.count)")…", role: .destructive) {
                        removing = model.drives.filter { marked.contains($0.id) }
                    }
                    .buttonStyle(.borderless).disabled(marked.isEmpty)
                    Button("Done") { editing = false; marked = [] }
                        .buttonStyle(.borderless).padding(.leading, 8)
                } else {
                    Button { adding = true } label: { Image(systemName: "plus").frame(width: 22, height: 20) }
                        .buttonStyle(.borderless).help("Add a drive").accessibilityLabel("Add Drive")
                        .disabled(!model.rcloneInstalled)
                    Button { removing = model.drives.filter { $0.id == model.selection } } label: {
                        Image(systemName: "minus").frame(width: 22, height: 20)
                    }
                    .buttonStyle(.borderless).help("Remove the selected drive").accessibilityLabel("Remove Drive")
                    .disabled(model.selection == nil)
                    Spacer()
                    Button("Edit") { editing = true; marked = [] }
                        .buttonStyle(.borderless).disabled(model.drives.isEmpty)
                        .help("Select drives to remove")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
        }
        .background(.bar)
    }
}

struct EmptyState: View {
    @EnvironmentObject var model: AppModel
    @Binding var adding: Bool
    var body: some View {
        VStack(spacing: 14) {
            DriveIcon(size: 96)
            Text("Mount a private Hugging Face bucket").font(.title2.weight(.semibold))
            Text(model.rcloneInstalled
                 ? "It appears in Finder and works like any other drive."
                 : "Hugging Drive's rclone is missing. Install Hugging Drive again with its install script.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
            Button("Add Drive") { adding = true }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(!model.rcloneInstalled)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct DriveDetail: View {
    @EnvironmentObject var model: AppModel
    var drive: Drive
    @State private var settingUpBackup = CommandLine.arguments.contains("--show-backup")
    @State private var restoring = false
    @State private var showingKey = false

    private var mounted: Bool { model.state(drive) == .mounted }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                DriveIcon(size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(drive.name).font(.system(size: 21, weight: .semibold))
                    Text("\(drive.location)  ·  private").font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(.secondary).textSelection(.enabled)
                        .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 8)
                Group {
                    if mounted {
                        Button("Show in Finder") { NSWorkspace.shared.open(model.mountPoint(drive)) }
                        Button("Unmount") { model.unmount(drive) }
                    } else if model.state(drive) == .stopped {
                        Button("Mount") { model.mount(drive) }.buttonStyle(.borderedProminent)
                    } else {
                        Button("Stop") { model.unmount(drive) }
                    }
                }
                .fixedSize()
            }

            Card {
                HStack(spacing: 14) {
                    StatusDot(color: model.statusColor(drive), size: 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline).font(.system(size: 13.5, weight: .semibold))
                        Text(explanation).font(.system(size: 12.5)).foregroundStyle(.secondary)
                        if let progress = model.preparing[drive.id], !mounted {
                            ProgressView(value: progress.fraction).padding(.top, 4)
                        }
                    }
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Time Machine").font(.system(size: 13.5, weight: .semibold))
                            Text(backupLine).font(.system(size: 12.5)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if model.busy.contains(drive.id) {
                            ProgressView().controlSize(.small)
                        } else if drive.backup != nil && model.backupVolumes[drive.id] != nil {
                            if model.isTimeMachineDestination(drive) {
                                Button("Back Up Now") { model.backUpNow(drive) }
                            } else {
                                Button("Add to Time Machine…") {
                                    Task { model.notes[drive.id] = await model.addToTimeMachine(drive) }
                                }
                            }
                        } else if drive.backup == nil {
                            Button("Set Up…") { settingUpBackup = true }.disabled(!mounted)
                        }
                    }
                    if let backup = model.backupProgress(drive) {
                        VStack(alignment: .leading, spacing: 5) {
                            if let fraction = backup.fraction {
                                ProgressView(value: fraction)
                            } else {
                                ProgressView().progressViewStyle(.linear)
                            }
                            Text(Self.backupDetail(backup)).font(.system(size: 12)).foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    if mounted && (drive.backup != nil || model.imageExists(drive)) {
                        Divider()
                        HStack {
                            Spacer()
                            if model.withRecoveryKey.contains(drive.id) {
                                Button("Show Recovery Key…") { showingKey = true }.buttonStyle(.link)
                            }
                            Button("Restore From This Drive…") { restoring = true }.buttonStyle(.link)
                        }
                    }
                }
            }

            if !model.cacheOnVolume || model.cacheNote != nil {
                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Cache").font(.system(size: 13.5, weight: .semibold))
                            Text(model.cacheNote ?? "Uploaded files leave the cache, but Time Machine's local snapshots keep them on this Mac's disk. On a volume of its own, the cache gives their space back at once.")
                                .font(.system(size: 12.5)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if model.movingCache {
                            ProgressView().controlSize(.small)
                        } else if !model.cacheOnVolume {
                            Button("Use a Separate Volume…") { Task { await model.moveCacheToVolume() } }
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack {
                Toggle("Mount when I log in", isOn: Binding(
                    get: { drive.mountAtLogin && model.mountAtLogin },
                    set: { on in
                        var changed = drive; changed.mountAtLogin = on; model.update(changed)
                        model.setMountAtLogin(model.drives.contains { $0.mountAtLogin })
                    }))
                    .toggleStyle(.switch)
                Spacer()
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .sheet(isPresented: $settingUpBackup) { BackupSheet(drive: drive) }
        .sheet(isPresented: $restoring) { RestoreSheet(drive: drive) }
        .sheet(isPresented: $showingKey) { RecoveryKeySheet(key: model.recoveryKey(drive) ?? "") }
    }

    private var headline: String {
        if model.notes[drive.id] != nil { return model.statusLine(drive) }
        switch model.state(drive) {
        case .mounted:
            return (model.uploads[drive.id]?.pending ?? 0) > 0 ? model.statusLine(drive) : "Mounted and up to date"
        default:
            return model.preparing[drive.id] != nil ? "Checking files saved on this Mac" : model.state(drive).label
        }
    }

    private var explanation: String {
        if let progress = model.preparing[drive.id], !mounted {
            return Self.checkingLine(progress, secondsLeft: model.preparingLeft[drive.id])
        }
        switch model.state(drive) {
        case .mounted:
            guard model.uploads[drive.id] != nil else { return "Looking at what is left to upload…" }
            let used = ByteCountFormatter.string(fromByteCount: model.uploads[drive.id]?.cacheBytes ?? 0, countStyle: .file)
            let fit = model.cacheFits[drive.id]
            let limit = fit?.limitGB ?? drive.cacheLimitGB
            let limited = Self.cacheLimitLine(fit).map { " " + $0 } ?? ""
            if let status = model.uploads[drive.id], status.pending > 0 {
                return Self.sendingLine(status, cacheLimitGB: limit) + limited
            }
            return "Everything on this drive is saved in the bucket. Cache: \(used) of \(limit) GB." + limited
        case .waitingForNetwork: return "The drive will come back by itself when this Mac is online."
        case .connecting, .reconnecting: return "This usually takes a few seconds."
        case .waitingForCache: return "Files that may not be uploaded yet are on the volume \u{201C}Hugging Drive Cache\u{201D}, which cannot be opened now. The drive comes back by itself once it can."
        case .stopped: return "Files that were not uploaded yet stay on this Mac and go up at the next mount."
        }
    }

    /// "Checking 410 of 46,948 files (estimated time remaining: 1 hr, 8 min); upload is
    /// proceeding in parallel. …" The parenthesis waits until there is a rate to go by.
    static func checkingLine(_ progress: Preparation, secondsLeft: TimeInterval?) -> String {
        let done = min(progress.checked, progress.total).formatted()
        let left = secondsLeft.map { " (estimated time remaining: \(RateEstimate.text(seconds: $0)))" } ?? ""
        return "Checking \(done) of \(progress.total.formatted()) files\(left); upload is proceeding in parallel. Drive will appear when this is done."
    }

    /// "Copying files (33%) · this session: 252.93 GB, 2,792,954 files · whole backup: 1.53 TB,
    /// 13,700,729 files · estimated time remaining: 5 hr, 37 min", from Time Machine's own report.
    /// Its byte and file counts are what this session copied; files an interrupted backup already
    /// holds are carried over without being counted there (674 GB on 2026-12-10), while its
    /// percentage covers the whole backup. So the two are shown apart, not as "X of Y".
    static func backupDetail(_ status: TimeMachineStatus) -> String {
        var parts: [String] = []
        if let percent = status.fraction { parts.append("\(status.phaseLabel) (\(Int((percent * 100).rounded(.down)))%)") }
        else { parts.append(status.phaseLabel) }
        let size = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        var session: [String] = [], whole: [String] = []
        if let bytes = status.bytes, let total = status.totalBytes, total > 0 { session.append(size(bytes)); whole.append(size(total)) }
        if let files = status.files, let total = status.totalFiles, total > 0 {
            session.append("\(files.formatted()) files"); whole.append("\(total.formatted()) files")
        }
        if !session.isEmpty { parts.append("this session: " + session.joined(separator: ", ")) }
        if !whole.isEmpty { parts.append("whole backup: " + whole.joined(separator: ", ")) }
        if status.fraction != nil, let left = status.secondsRemaining {
            parts.append("estimated time remaining: \(RateEstimate.text(seconds: left))")
        }
        return parts.joined(separator: " · ")
    }

    /// "New files are safe on this Mac: 10.5 GB still to send to the bucket, at 11 MB/s. Cache: 20 GB
    /// of 20 GB." The cache stays near its limit while uploads go on (sent pieces stay cached until
    /// space is needed), so what is left to send is the number that shows progress.
    static func sendingLine(_ status: UploadStatus, cacheLimitGB: Int) -> String {
        let size = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        var line = "New files are safe on this Mac: \(size(status.unsentBytes)) still to send to the bucket"
        if let speed = status.bytesPerSecond, speed >= 1_000 { line += ", at \(size(Int64(speed)))/s" }
        return line + ". Cache: \(size(status.cacheBytes)) of \(cacheLimitGB) GB."
    }

    /// "Cache limited to 18 GB of 50 GB: this Mac has only 31 GB free."
    /// Nothing when the drive runs with the limit chosen for it.
    static func cacheLimitLine(_ fit: CacheFit?) -> String? {
        guard let fit, fit.limited else { return nil }
        let free = ByteCountFormatter.string(fromByteCount: fit.freeBytes, countStyle: .file)
        return "Cache limited to \(fit.limitGB) GB of \(fit.chosenGB) GB: this Mac has only \(free) free."
    }

    /// "Paused while uploads catch up: 10.5 GB still to send. The backup goes on by itself at
    /// 10 GB, in about 1 min."
    static func pausedLine(unsentBytes: Int64?, resumeBytes: Int64, bytesPerSecond: Double?) -> String {
        guard let unsent = unsentBytes else { return "Paused while uploads catch up. It goes on by itself." }
        let size = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        var line = "Paused while uploads catch up: \(size(unsent)) still to send. The backup goes on by itself at \(size(resumeBytes))"
        if unsent <= resumeBytes { line = "Uploads have caught up: the backup goes on in a moment" }
        else if let speed = bytesPerSecond, speed >= 1_000 {
            line += ", in about \(RateEstimate.text(seconds: Double(unsent - resumeBytes) / speed))"
        }
        return line + "."
    }

    /// Between backups: when the last one to this drive finished. Time Machine also reports on any
    /// other backup disks this Mac has, so a failure shown there is not taken for this drive's.
    static func readyLine(lastBackup: Date?, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let last = lastBackup else { return "Backing up to this drive. No backup has finished yet." }
        let time = last.formatted(date: .omitted, time: .shortened)
        let day: String
        if calendar.isDate(last, inSameDayAs: now) { day = "today at \(time)" }
        else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(last, inSameDayAs: yesterday) {
            day = "yesterday at \(time)"
        } else { day = "\(last.formatted(date: .abbreviated, time: .omitted)) at \(time)" }
        return "Backing up to this drive. Last backup finished \(day)."
    }

    /// Why no backup runs right now, when the app will start one by itself.
    static func waitingLine(paused: Bool, retryAt: Date?, damaged: Bool = false, uploads: UploadStatus? = nil,
                            resumeBytes: Int64 = 0, freeBytes: Int64? = nil,
                            waitsForConnection: Bool = false, ownVolume: Bool = false, now: Date = Date()) -> String? {
        if damaged {
            return "Time Machine checked this backup, found it damaged and will not add to it. It needs a new backup."
        }
        let enough = DiskGuard.resumeAt(ownVolume: ownVolume)
        if paused, let free = freeBytes, free < enough {
            let size = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
            return "Paused while this Mac is low on space: \(size(free)) is free. The backup goes on by itself once \(size(enough)) is free."
        }
        if paused {
            return pausedLine(unsentBytes: uploads?.unsentBytes, resumeBytes: resumeBytes, bytesPerSecond: uploads?.bytesPerSecond)
        }
        guard let retryAt else { return nil }
        if waitsForConnection {
            return "The last backup did not finish. The connection is very slow; trying again when it is faster."
        }
        if retryAt <= now.addingTimeInterval(5) { return "The last backup did not finish. Trying again now." }
        return "The last backup did not finish. Trying again at \(retryAt.formatted(date: .omitted, time: .shortened))."
    }

    private var backupLine: String {
        if model.backupProgress(drive) != nil { return "Backing up to this drive now." }
        if drive.backup != nil, model.backupVolumes[drive.id] != nil,
           let waiting = Self.waitingLine(paused: model.pausedForUploads(drive.id), retryAt: model.retryAt[drive.id],
                                          damaged: model.damaged.contains(drive.id), uploads: model.uploads[drive.id],
                                          resumeBytes: Int64(Double(model.cacheFits[drive.id]?.limitBytes ?? Int64(drive.cacheLimitGB) * 1_000_000_000)
                                                             * DiskGuard.resumeFraction),
                                          freeBytes: model.freeBytes,
                                          waitsForConnection: model.slowConnection.contains(drive.id),
                                          ownVolume: model.cacheOnVolume) {
            return waiting
        }
        if drive.backup == nil {
            return model.imageExists(drive) ? "This drive holds a backup made on another Mac."
                                            : "Keep an encrypted backup of this Mac in the bucket."
        }
        if model.backupVolumes[drive.id] == nil { return mounted ? "Opening the backup disk…" : "Mount the drive to back up." }
        return model.isTimeMachineDestination(drive) ? Self.readyLine(lastBackup: model.lastBackup[drive.id])
                                                     : "The backup disk \u{201C}\(model.backupVolumes[drive.id]?.lastPathComponent ?? "")\u{201D} is ready but is not in Time Machine yet."
    }
}

// MARK: - Sheets

struct AddDriveSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var bucket = ""
    @State private var accessKey = ""
    @State private var secretKey = ""
    @State private var cacheLimit = Drive.defaultCacheLimitGB
    @State private var mountAtLogin = true
    @State private var problem: String?
    @State private var working = false
    @State private var fetchingKeys = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                DriveIcon(size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add a drive").font(.system(size: 18, weight: .semibold))
                    Text("Mount a private Hugging Face bucket on this Mac.").foregroundStyle(.secondary)
                }
            }
            field("Bucket") {
                TextField("username/bucket or username/bucket/folder", text: $bucket).font(.system(.body, design: .monospaced))
                hint("The bucket must be private. Hugging Drive will not mount a public one. Add a folder after the bucket name to make the drive that folder only (it need not exist yet); several Macs can then back up to one bucket, each to its own folder.")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Keys").font(.system(size: 12.5, weight: .semibold))
                Button("Get Keys From Hugging Face…") { fetchingKeys = true }
                hint("Sign in on Hugging Face's own page and generate S3 credentials; they are filled in below. Or paste the pair yourself: Hugging Face labels them AWS access key ID (starts with HFAK) and AWS secret access key. The token itself (starts with hf_) is not one of them.")
            }
            field("Access key ID") {
                TextField("HFAK…", text: $accessKey).font(.system(.body, design: .monospaced))
            }
            field("Secret access key") {
                SecureField("", text: $secretKey)
                hint("Both keys are stored in your Mac's keychain.")
            }
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Local cache limit").font(.system(size: 13, weight: .semibold))
                    hint("Disk space the drive may use while files upload")
                }
                Spacer()
                Picker("", selection: $cacheLimit) {
                    ForEach([5, 10, 20, 50, 100], id: \.self) { Text("\($0) GB").tag($0) }
                }.labelsHidden().frame(width: 100)
            }
            Toggle("Mount when I log in", isOn: $mountAtLogin).toggleStyle(.switch)
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle").font(.system(size: 12.5))
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Drive") { add() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(working || bucket.isEmpty || accessKey.isEmpty || secretKey.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(.horizontal, 28).padding(.vertical, 24)
        .frame(width: 480)
        .sheet(isPresented: $fetchingKeys) {
            KeyFetcherSheet(bucket: (try? Drive.parseBucketID(bucket)).map { ($0.namespace, $0.bucket) }) { access, secret in accessKey = access; secretKey = secret }
        }
    }

    private func add() {
        working = true; problem = nil
        Task {
            problem = await model.addDrive(bucketText: bucket, accessKey: accessKey, secretKey: secretKey,
                                           cacheLimitGB: cacheLimit, mountAtLogin: mountAtLogin)
            working = false
            if problem == nil {
                if mountAtLogin { model.setMountAtLogin(true) }
                dismiss()
            }
        }
    }
}

struct BackupSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var drive: Drive
    @State private var size = 4000
    @State private var key = Keychain.generateRecoveryKey()
    @State private var saved = false
    @State private var problem: String?
    @State private var working = false
    @State private var diskToAdd: String?          // set once the disk is ready to add in Settings

    var body: some View {
        Group {
            if let diskToAdd { lastStep(diskToAdd) } else { setup }
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .frame(width: 480)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Back up this Mac to \(drive.name)").font(.system(size: 18, weight: .semibold))
                Text("Hugging Drive creates an encrypted disk inside the bucket and shares it with Time Machine on this Mac. Only the parts that change are uploaded.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Largest size").font(.system(size: 13, weight: .semibold))
                    hint("The disk grows as needed up to this size")
                }
                Spacer()
                Picker("", selection: $size) {
                    Text("250 GB").tag(250); Text("500 GB").tag(500); Text("1 TB").tag(1000)
                    Text("2 TB").tag(2000); Text("4 TB").tag(4000)
                }.labelsHidden().frame(width: 100)
            }
            RecoveryKeyBox(key: key)
            Toggle("I saved the recovery key somewhere other than this Mac", isOn: $saved)
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle").font(.system(size: 12.5))
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                Button("Create Backup Disk") {
                    working = true; problem = nil
                    Task {
                        let outcome = await model.setUpBackup(drive, sizeGB: size, recoveryKey: key)
                        working = false
                        switch outcome {
                        case .done: dismiss()
                        case .problem(let message): problem = message
                        case .needsFullDiskAccess(let name): diskToAdd = name
                        }
                    }
                }
                .buttonStyle(.borderedProminent).disabled(!saved || working)
            }
        }
    }

    private func lastStep(_ disk: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("One step left").font(.system(size: 18, weight: .semibold))
            Text("The backup disk \u{201C}\(disk)\u{201D} is ready. macOS lets an app add a backup destination to Time Machine only if the app has Full Disk Access.")
                .fixedSize(horizontal: false, vertical: true)
            Text("1. In the settings that just opened, turn on Hugging Drive under Full Disk Access. If it is not listed, add it with the + button.\n2. Reopen Hugging Drive if macOS asks.\n3. Click Add to Time Machine and enter your password.")
                .font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle").font(.system(size: 12.5))
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                Button("Open Full Disk Access Settings") { model.openFullDiskAccessSettings() }
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("Later") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add to Time Machine") {
                    working = true; problem = nil
                    Task {
                        problem = await model.addToTimeMachine(drive)
                        working = false
                        if problem == nil { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent).disabled(working)
            }
        }
    }
}

struct RecoveryKeyBox: View {
    var key: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recovery key").font(.system(size: 13.5, weight: .semibold))
            Text(twoLines).font(.system(size: 15, design: .monospaced)).textSelection(.enabled).lineSpacing(5)
            hint("You need this key to restore on another Mac. It is saved in this Mac's keychain, which will not help if this Mac is lost. Keep a copy somewhere else.")
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(key, forType: .string)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.yellow.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.yellow.opacity(0.45)))
    }

    private var twoLines: String {
        let groups = key.split(separator: "-")
        guard groups.count > 4 else { return key }
        let half = groups.count / 2
        return groups[..<half].joined(separator: "-") + "\n" + groups[half...].joined(separator: "-")
    }
}

struct RecoveryKeySheet: View {
    @Environment(\.dismiss) private var dismiss
    var key: String
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RecoveryKeyBox(key: key)
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(24).frame(width: 440)
    }
}

struct RestoreSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var drive: Drive
    @State private var key = ""

    private var volume: URL? { model.backupVolumes[drive.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Restore from \(drive.name)").font(.system(size: 18, weight: .semibold))
            if volume != nil {
                Text("The backup disk is open. Open its backups to use them like any Time Machine disk.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    Button("Open the Backups") {
                        Task { model.notes[drive.id] = await model.openBackups(drive) }
                    }
                    hint("Opens them read-only in Finder, and makes them available to Migration Assistant.")
                    Button("Open Migration Assistant") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Migration Assistant.app"))
                    }
                    hint("Moves a whole account, apps and settings onto this Mac.")
                    if let note = model.notes[drive.id] {
                        Label(note, systemImage: "exclamationmark.circle").font(.system(size: 12.5)).foregroundStyle(.orange)
                    }
                }
            } else {
                Text("Enter the recovery key that was shown when this backup was set up.")
                    .foregroundStyle(.secondary)
                TextField("XXXXX-XXXXX-XXXXX-XXXXX-XXXXX-XXXXX-XXXXX-XXXXX", text: $key)
                    .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                if let note = model.notes[drive.id] {
                    Label(note, systemImage: "exclamationmark.circle").font(.system(size: 12.5)).foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(volume == nil ? "Cancel" : "Done") { dismiss() }.keyboardShortcut(.cancelAction)
                if volume == nil {
                    Button("Open Backup") {
                        model.notes[drive.id] = nil
                        model.attachBackup(drive, readOnly: true,
                                           key: key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
                    }
                    .buttonStyle(.borderedProminent).disabled(key.count < 20)
                }
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .frame(width: 480, height: 300)
        .onAppear { key = model.recoveryKey(drive) ?? "" }
    }
}

// MARK: - Menu bar

struct MenuBarContent: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.drives.isEmpty {
                Text("No drives yet").foregroundStyle(.secondary).padding(14)
            }
            ForEach(model.drives) { drive in
                HStack(spacing: 10) {
                    DriveIcon(size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(drive.name).font(.system(size: 13.5, weight: .semibold))
                        HStack(spacing: 6) {
                            StatusDot(color: model.statusColor(drive))
                            Text(model.statusLine(drive)).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { model.state(drive) != .stopped },
                        set: { $0 ? model.mount(drive) : model.unmount(drive) }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.small)
                        .accessibilityLabel("Mount \(drive.name)")
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
            Divider().padding(.vertical, 4)
            menuButton("Open Hugging Drive…") {
                openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true)
            }
            if model.backupVolumes.isEmpty == false {
                menuButton("Back Up Now") { model.drives.filter { model.backupVolumes[$0.id] != nil }.forEach { model.backUpNow($0) } }
            }
            switch model.updateState {
            case .available: menuButton("Update Hugging Drive") { model.installUpdate() }
            default: EmptyView()
            }
            menuButton(model.updateState == .checking ? "Checking for Updates…" : "Check for Updates…") {
                model.checkForUpdates(manual: true)
                openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true)
            }
            menuButton("About Hugging Drive") {
                openWindow(id: "about"); NSApp.activate(ignoringOtherApps: true)
            }
            SettingsLink {
                Text("Settings…").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 6)
            menuButton(model.quitting ? "Closing the drives…" : "Quit") { NSApp.terminate(nil) }
                .disabled(model.quitting)
        }
        .padding(.vertical, 6)
        .frame(width: 320)
    }

    private func menuButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 6)
    }
}

// MARK: - Small helpers

@ViewBuilder
func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 6) {
        Text(label).font(.system(size: 12.5, weight: .semibold))
        content()
    }
}

func hint(_ text: String) -> some View {
    Text(text).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
}

// MARK: - Updates

/// At the top of the window, like the drive's other cards: a newer version, and the update
/// itself, with a bar that follows the build. Once built, the app puts the new version in place
/// and restarts by itself.
struct UpdateCard: View {
    @EnvironmentObject var model: AppModel

    struct Content: Equatable {
        var title: String
        var detail: String
        var button: String?
        var progress: Double?
    }

    /// What the card says at each step. Nothing while all is current.
    static func content(_ state: AppModel.UpdateState) -> Content? {
        switch state {
        case .none, .checking, .upToDate: return nil
        case .confirmedUpToDate:
            return Content(title: "Hugging Drive is up to date", detail: "You have the latest version.", button: "OK")
        case .available(let behind):
            return Content(title: "A new version of Hugging Drive is available",
                           detail: "\(behind) change\(behind == 1 ? "" : "s") since this version. Updating takes a few minutes; drives and backups carry on, and the app restarts by itself at the end.",
                           button: "Update")
        case .building(let progress):
            return Content(title: "Updating Hugging Drive",
                           detail: "\(progress.step)… \(Int((progress.fraction * 100).rounded()))%",
                           progress: progress.fraction)
        case .ready:
            return Content(title: "Updating Hugging Drive",
                           detail: "Restarting into the new version. A running backup stops and goes on by itself.",
                           progress: 1)
        case .failed(let reason):
            return Content(title: "The update did not finish", detail: reason, button: "Try Again")
        }
    }

    var body: some View {
        if let content = Self.content(model.updateState) {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        Image(systemName: icon).font(.system(size: 20)).foregroundStyle(tint)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(content.title).font(.system(size: 13.5, weight: .semibold))
                            Text(content.detail).font(.system(size: 12.5)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 8)
                        if let button = content.button {
                            Button(button) { act() }
                                .buttonStyle(.borderedProminent)
                                .fixedSize()
                        }
                    }
                    if let progress = content.progress {
                        ProgressView(value: progress).padding(.leading, 36)
                            .animation(.easeOut(duration: 0.3), value: progress)
                    }
                }
            }
        }
    }

    private var icon: String {
        switch model.updateState {
        case .failed: return "exclamationmark.triangle.fill"
        case .confirmedUpToDate: return "checkmark.circle.fill"
        default: return "arrow.down.circle.fill"
        }
    }

    private var tint: Color {
        switch model.updateState {
        case .failed: return .orange
        case .confirmedUpToDate: return .green
        default: return .accentColor
        }
    }

    private func act() {
        switch model.updateState {
        case .available: model.installUpdate()
        case .failed: model.updateState = .none; model.checkForUpdates(manual: true)
        case .confirmedUpToDate: model.updateState = .upToDate
        default: break
        }
    }
}

// MARK: - About

struct AboutView: View {
    static let repository = URL(string: "https://github.com/ContextLab/hugging-drive")!
    static let lab = URL(string: "https://context-lab.com")!

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build"
    }

    var body: some View {
        VStack(spacing: 10) {
            DriveIcon(size: 96)
            Text("Hugging Drive").font(.system(size: 20, weight: .semibold))
            Text("Version \(version)\(Updater.commit().map { " (\($0.prefix(7)))" } ?? "")")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            Text("Mounts private Hugging Face buckets as drives on your Mac, and keeps Time Machine backups in them.")
                .font(.system(size: 12.5)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                .frame(maxWidth: 300).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                Link("Source code on GitHub", destination: Self.repository)
                Link("Contextual Dynamics Lab", destination: Self.lab)
            }
            .font(.system(size: 13)).padding(.top, 6)
        }
        .padding(.horizontal, 32).padding(.vertical, 26)
        .frame(width: 380)
    }
}
