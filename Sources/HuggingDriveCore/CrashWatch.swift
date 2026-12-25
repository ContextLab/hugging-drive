import Foundation

/// Opens the app again when it ended without quitting (a crash, or macOS or someone killed it).
/// The drives and their backups need the app: on 2026-12-24 16:28 it crashed between pausing a
/// backup and starting it again, and the backup stayed stopped until the app was opened by hand.
///
/// A small script waits for the app to end. A quit clears the marker first (`quitting`), so the
/// script leaves a closed app closed.
public struct CrashWatch {
    /// Holds the running app's process ID; gone once the app has begun to quit.
    public let marker: URL
    /// The times the app was opened again, one per line, in seconds since 1970.
    public let history: URL
    private let script: URL

    /// An app that keeps crashing is left closed after this many tries within `window` seconds.
    public static let mostReopens = 3
    public static let window = 600

    public init(folder: URL) {
        marker = folder.appendingPathComponent("app-running")
        history = folder.appendingPathComponent("app-reopened")
        script = folder.appendingPathComponent("reopen-after-crash.sh")
    }

    /// The command that opens the app at `bundle` the way the login item does: without its window.
    public static func openCommand(bundle: URL) -> [String] {
        ["/usr/bin/open", "-g", "-a", bundle.path, "--args", "--background"]
    }

    static func text(pid: Int32, marker: URL, history: URL, reopen: [String]) -> String {
        func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return """
            #!/bin/bash
            marker=\(quote(marker.path)); history=\(quote(history.path))
            while kill -0 \(pid) 2>/dev/null; do sleep 1; done
            # Quit, or already open again with its own watch.
            [ "$(cat "$marker" 2>/dev/null)" = \(pid) ] || exit 0
            now=$(date +%s)
            recent=$(awk -v since=$((now - \(window))) '$1 > since' "$history" 2>/dev/null)
            [ "$(printf '%s' "$recent" | grep -c .)" -lt \(mostReopens) ] || exit 0
            printf '%s\\n' $recent "$now" > "$history"
            \(reopen.map(quote).joined(separator: " "))
            """
    }

    /// Mark process `pid` as running and start the script that waits for it to end. The script
    /// runs on its own, so it outlives the app.
    @discardableResult
    public func start(pid: Int32, reopen: [String]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
            try "\(pid)".write(to: marker, atomically: true, encoding: .utf8)
            try Self.text(pid: pid, marker: marker, history: history, reopen: reopen)
                .write(to: script, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
            process.arguments = ["/bin/bash", script.path]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            return true
        } catch {
            return false
        }
    }

    /// The app is quitting on purpose: leave it closed.
    public func quitting() { try? FileManager.default.removeItem(at: marker) }
}
