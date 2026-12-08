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
    // `--show-add` opens the sheet at launch (used for the README screenshots).
    @State private var adding = CommandLine.arguments.contains("--show-add")

    var body: some View {
        NavigationSplitView {
            List(model.drives, selection: $model.selection) { drive in
                HStack(spacing: 10) {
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
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            // The detail states the room it needs. Without it the window could be narrower than
            // sidebar plus detail, and the sidebar slid under the window's left edge.
            Group {
                if let drive = model.drives.first(where: { $0.id == model.selection }) {
                    DriveDetail(drive: drive)
                } else {
                    EmptyState(adding: $adding)
                }
            }
            .frame(minWidth: 560)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label("Add Drive", systemImage: "plus") }
                    .help("Add a drive")
            }
        }
        .navigationTitle("Hugging Drive")
        .sheet(isPresented: $adding) { AddDriveSheet() }
        .frame(minWidth: 800, minHeight: 500)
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
                 ? "It appears in Finder like any drive, and can hold your Time Machine backups."
                 : "Hugging Drive needs rclone. In Terminal, run: brew install rclone")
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
    @State private var confirmingRemove = false

    private var mounted: Bool { model.state(drive) == .mounted }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                DriveIcon(size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(drive.name).font(.system(size: 21, weight: .semibold))
                    Text("\(drive.bucketID)  ·  private").font(.system(size: 12.5, design: .monospaced))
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
                    if mounted && (drive.backup != nil || model.imageExists(drive)) {
                        Divider()
                        HStack {
                            Spacer()
                            if model.recoveryKey(drive) != nil {
                                Button("Show Recovery Key…") { showingKey = true }.buttonStyle(.link)
                            }
                            Button("Restore From This Drive…") { restoring = true }.buttonStyle(.link)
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
                Button("Remove Drive…", role: .destructive) { confirmingRemove = true }.buttonStyle(.link)
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 24)
        .sheet(isPresented: $settingUpBackup) { BackupSheet(drive: drive) }
        .sheet(isPresented: $restoring) { RestoreSheet(drive: drive) }
        .sheet(isPresented: $showingKey) { RecoveryKeySheet(key: model.recoveryKey(drive) ?? "") }
        .confirmationDialog("Remove \(drive.name) from this Mac?", isPresented: $confirmingRemove) {
            Button("Remove Drive", role: .destructive) { model.remove(drive) }
        } message: {
            Text("The bucket and everything in it stay on Hugging Face. The saved keys and recovery key are deleted from this Mac's keychain, so keep your copy of the recovery key.")
        }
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
            let done = min(progress.checked, progress.total).formatted()
            return "\(done) of \(progress.total.formatted()) files from last time checked. They were not uploaded before the drive stopped; the drive appears when this is done, and they upload meanwhile."
        }
        switch model.state(drive) {
        case .mounted:
            let used = ByteCountFormatter.string(fromByteCount: model.uploads[drive.id]?.cacheBytes ?? 0, countStyle: .file)
            if (model.uploads[drive.id]?.pending ?? 0) > 0 {
                return "New files are safe on this Mac and are being sent to the bucket. Cache: \(used) of \(drive.cacheLimitGB) GB."
            }
            return "Everything on this drive is saved in the bucket. Cache: \(used) of \(drive.cacheLimitGB) GB."
        case .waitingForNetwork: return "The drive will come back by itself when this Mac is online."
        case .connecting, .reconnecting: return "This usually takes a few seconds."
        case .stopped: return "Files that were not uploaded yet stay on this Mac and go up at the next mount."
        }
    }

    private var backupLine: String {
        if drive.backup == nil {
            return model.imageExists(drive) ? "This drive holds a backup made on another Mac."
                                            : "Keep an encrypted backup of this Mac in the bucket."
        }
        if model.backupVolumes[drive.id] == nil { return mounted ? "Opening the backup disk…" : "Mount the drive to back up." }
        return model.isTimeMachineDestination(drive) ? "Backing up to this drive."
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
    @State private var cacheLimit = 20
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
                TextField("username/bucket", text: $bucket).font(.system(.body, design: .monospaced))
                hint("The bucket must be private. Hugging Drive will not mount a public one.")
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
            KeyFetcherSheet(bucket: try? Drive.parseBucketID(bucket)) { access, secret in accessKey = access; secretKey = secret }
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
            SettingsLink {
                Text("Settings…").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 6)
            menuButton("Quit") { model.unmountAll(); NSApp.terminate(nil) }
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
