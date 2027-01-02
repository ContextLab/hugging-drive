import SwiftUI
import HuggingDriveCore

@main
struct HuggingDriveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel
    // By default the app lives in the menu bar and stays out of the Dock; both can be changed.
    @AppStorage("menuBarItem") private var showMenuBarItem = true
    @AppStorage("showInDock") private var showInDock = false

    init() {
        // `--render-icon FILE` draws the app icon to a PNG and exits (used by the build script).
        let arguments = CommandLine.arguments
        if let flag = arguments.firstIndex(of: "--render-icon"), arguments.count > flag + 1 {
            MainActor.assumeIsolated { IconRenderer.write(to: arguments[flag + 1]) }
            exit(0)
        }
        // Demo mode keeps everything, the login item included, inside its own folder.
        let model: AppModel
        if let flag = arguments.firstIndex(of: "--demo"), arguments.count > flag + 1 {
            let agents = URL(fileURLWithPath: arguments[flag + 1]).appendingPathComponent("LaunchAgents")
            model = AppModel(store: Self.store(), endpoint: "http://127.0.0.1:18555",
                             loginItem: LoginItem(directory: agents))
        } else {
            model = AppModel(store: Self.store())
        }
        _model = StateObject(wrappedValue: model)
        AppDelegate.model = model
    }

    /// `--demo DIR` runs against a throwaway folder and keychain service with sample
    /// drives, for screenshots and for trying the interface without real keys.
    private static func store() -> DriveStore {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--demo"), arguments.count > flag + 1 else { return DriveStore() }
        let base = URL(fileURLWithPath: arguments[flag + 1])
        let store = DriveStore(paths: DrivePaths(root: base.appendingPathComponent("support"),
                                            caches: base.appendingPathComponent("caches"),
                                            logs: base.appendingPathComponent("logs"),
                                            mounts: base.appendingPathComponent("mounts")),
                          keychain: Keychain(service: "com.contextlab.hugging-drive.demo"))
        // First run: two sample drives that point at the local test server scripts/demo.sh starts.
        if store.load().isEmpty {
            let endpoint = "http://127.0.0.1:18555"
            let samples = [
                Drive(id: "demo-backups", name: "Backups", namespace: "username", bucket: "backups", endpoint: endpoint),
                Drive(id: "demo-lab", name: "Lab data", namespace: "username", bucket: "lab-data",
                      mountAtLogin: false, endpoint: endpoint),
            ]
            try? store.save(samples)
            for drive in samples {
                try? store.saveCredentials(Credentials(accessKey: "demokey", secretKey: "demosecret12345"), for: drive)
            }
        }
        return store
    }

    var body: some Scene {
        Window("Hugging Drive", id: "main") {
            MainWindow().environmentObject(model)
        }
        .defaultSize(width: 860, height: 560)
        .commands {
            CommandGroup(replacing: .appInfo) {
                AboutCommand()
                Button("Check for Updates…") { model.checkForUpdates(manual: true) }
            }
        }

        Window("About Hugging Drive", id: "about") { AboutView() }
            .windowResizability(.contentSize)
            .windowStyle(.hiddenTitleBar)

        Settings {
            Form {
                Toggle("Show Hugging Drive in the menu bar", isOn: $showMenuBarItem)
                Toggle("Show Hugging Drive in the Dock", isOn: $showInDock)
                Text("At least one stays on, so the app can always be reached. Drives stay mounted when the window is closed.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(24).frame(width: 440)
            .onChange(of: showMenuBarItem) { _, on in if !on { showInDock = true } }
            .onChange(of: showInDock) { _, on in
                if !on { showMenuBarItem = true }
                NSApp.setActivationPolicy(on ? .regular : .accessory)
                if on { NSApp.applicationIconImage = DriveArtwork.image(pixels: 1024) }
                NSApp.activate(ignoringOtherApps: true)
            }
        }

        MenuBarExtra(isInserted: $showMenuBarItem) {
            MenuBarContent().environmentObject(model)
        } label: {
            Image(systemName: "externaldrive.fill")
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor static var model: AppModel?

    private var signals: [DispatchSourceSignal] = []
    /// Opens the app again after a crash; none for demo runs and copies run outside an app bundle.
    private static let crashWatch: CrashWatch? = {
        guard Bundle.main.bundleURL.pathExtension == "app", !CommandLine.arguments.contains("--demo") else { return nil }
        return CrashWatch(folder: DrivePaths.standard.root)
    }()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.crashWatch?.start(pid: getpid(), reopen: CrashWatch.openCommand(bundle: Bundle.main.bundleURL))
        // macOS 26 and later put a gray plate behind an app icon file that is not its
        // rounded-square shape. An icon set by the running app is shown in the Dock as given.
        NSApp.applicationIconImage = DriveArtwork.image(pixels: 1024)
        // Out of the Dock unless the person asked for it (Info.plist starts the app without one).
        if UserDefaults.standard.bool(forKey: "showInDock") {
            NSApp.setActivationPolicy(.regular)
            NSApp.applicationIconImage = DriveArtwork.image(pixels: 1024)   // again: the Dock tile is new
        }
        if !CommandLine.arguments.contains("--background") { NSApp.activate(ignoringOtherApps: true) }
        // `kill`, logout and shutdown must unmount too, not only Quit.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            // Not NSApp.terminate: that is refused while a sheet is open.
            source.setEventHandler {
                // Already quitting: what is being closed must not be cut off here.
                if MainActor.assumeIsolated({ Self.model?.quitting == true }) { return }
                Self.crashWatch?.quitting()
                Self.quitEvenIfUnmountingStalls()
                MainActor.assumeIsolated { Self.model?.finishUpdateOnQuit(); Self.model?.unmountAll() }
                exit(0)
            }
            source.resume()
            signals.append(source)
        }
        // Opened at login: stay in the menu bar without showing the window. It is hidden, not
        // closed: a window closed this early came back empty when the app was opened again.
        if CommandLine.arguments.contains("--background") {
            Self.mainWindows().forEach { $0.orderOut(nil) }
        }
    }

    static func mainWindows() -> [NSWindow] {
        NSApp.windows.filter { $0.identifier?.rawValue.contains("main") == true }
    }

    // Opening the app again (Finder, Spotlight, the Dock) shows its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag, let window = Self.mainWindows().first else { return true }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return false
    }

    // Closing the window leaves the drives mounted; the menu bar item keeps running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// However the app is quit, the drives are closed first, with the window still alive.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard let model = Self.model else { return .terminateNow }
            guard !model.quitting else { return .terminateLater }    // asked again while closing
            Self.crashWatch?.quitting()
            Self.quitEvenIfUnmountingStalls()
            model.finishUpdateOnQuit()
            Task { @MainActor in
                await model.takeDown()
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }

    /// Unmounting can stall when a drive's connection is gone. The app must still quit:
    /// anything not yet uploaded is safe in the cache and goes up at the next mount.
    static func quitEvenIfUnmountingStalls(after seconds: TimeInterval = 240) {
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { exit(0) }
    }
}

@MainActor
enum IconRenderer {
    static func write(to path: String) {
        guard let tiff = DriveArtwork.image(pixels: 1024).tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("could not render the icon\n".utf8)); exit(1)
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

/// The app menu's "About Hugging Drive", opening the app's own About window.
struct AboutCommand: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("About Hugging Drive") { openWindow(id: "about"); NSApp.activate(ignoringOtherApps: true) }
    }
}
