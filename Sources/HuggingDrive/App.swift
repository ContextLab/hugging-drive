import SwiftUI
import HuggingDriveCore

@main
struct HuggingDriveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model: AppModel
    // The menu bar item is off unless the person turns it on in Settings.
    @AppStorage("showMenuBarItem") private var showMenuBarItem = false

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
        .defaultSize(width: 760, height: 540)

        Settings {
            Form {
                Toggle("Show Hugging Drive in the menu bar", isOn: $showMenuBarItem)
                Text("Drives stay mounted when the window is closed. Click the Dock icon to open it again.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(24).frame(width: 420)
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        // macOS 26 and later put a gray plate behind an app icon file that is not its
        // rounded-square shape. An icon set by the running app is shown in the Dock as given.
        NSApp.applicationIconImage = DriveArtwork.image(pixels: 1024)
        // `kill`, logout and shutdown must unmount too, not only Quit.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            // Not NSApp.terminate: that is refused while a sheet is open.
            source.setEventHandler {
                MainActor.assumeIsolated { Self.model?.unmountAll() }
                exit(0)
            }
            source.resume()
            signals.append(source)
        }
        // Opened at login: stay in the menu bar without showing the window.
        if CommandLine.arguments.contains("--background") {
            NSApp.windows.filter { $0.identifier?.rawValue.contains("main") == true }.forEach { $0.close() }
        }
    }

    // Closing the window leaves the drives mounted; the menu bar item keeps running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { Self.model?.unmountAll() }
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
