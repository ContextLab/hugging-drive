import Foundation

/// Result of running a command-line tool to completion.
public struct ShellResult {
    public let status: Int32
    public let output: String
    public let error: String
    public var succeeded: Bool { status == 0 }
}

public enum Shell {
    /// Run `executable` with `arguments`, optionally feeding `input` on stdin, and wait
    /// (for at most `timeout` seconds, when one is given).
    /// Output is read on background queues so a chatty tool cannot fill a pipe and hang.
    @discardableResult
    public static func run(_ executable: String, _ arguments: [String],
                           input: String? = nil,
                           environment: [String: String]? = nil,
                           timeout: TimeInterval? = nil,
                           onLine: ((String) -> Void)? = nil) -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let environment { process.environment = environment }
        let out = Pipe(), err = Pipe(), stdin = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = input == nil ? FileHandle.nullDevice : stdin
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        // Not `waitUntilExit`: on the main thread it runs the app's other work while it waits. The window
        // was drawn again in the middle of its own layout, and the app most likely crashed of that
        // (2026-12-24 16:28 and 2026-12-31 04:52).
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch {
            return ShellResult(status: -1, output: "", error: "\(error.localizedDescription)")
        }
        // Both streams are read as they come, so `onLine` sees each line while the tool runs
        // (a build's progress); lines from the two streams are handed over one at a time.
        // A last line without an end is handed over when both streams have ended: a stream that ends
        // says nothing about whole lines of the other that are still on their way.
        let lines = DispatchQueue(label: "Shell.run.lines")
        var unfinished: [String] = []
        func read(_ handle: FileHandle, into store: @escaping (Data) -> Void) {
            group.enter()
            DispatchQueue.global().async {
                var all = Data(), pending = Data()
                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    all.append(chunk)
                    guard let onLine else { continue }
                    pending.append(chunk)
                    while let end = pending.firstIndex(of: 0x0A) {
                        let line = String(decoding: pending[pending.startIndex..<end], as: UTF8.self)
                        pending.removeSubrange(pending.startIndex...end)
                        lines.sync { onLine(line) }
                    }
                }
                if onLine != nil, !pending.isEmpty {
                    let line = String(decoding: pending, as: UTF8.self)
                    lines.sync { unfinished.append(line) }
                }
                store(all)
                group.leave()
            }
        }
        read(out.fileHandleForReading) { outData = $0 }
        read(err.fileHandleForReading) { errData = $0 }
        if let input {
            stdin.fileHandleForWriting.write(Data(input.utf8))
            try? stdin.fileHandleForWriting.close()
        }
        // Some tools never return (unmounting a drive whose server is gone). With a time limit
        // the tool is stopped and reported as failed, so the caller is not stuck with it.
        if let timeout {
            let deadline = Date().addingTimeInterval(timeout)
            while process.isRunning && Date() < deadline { usleep(50_000) }
            if process.isRunning {
                process.terminate()
                usleep(500_000)
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        ended.wait()
        group.wait()
        if let onLine { lines.sync { unfinished.forEach(onLine) } }
        return ShellResult(status: process.terminationStatus,
                           output: String(decoding: outData, as: UTF8.self),
                           error: String(decoding: errData, as: UTF8.self))
    }

    /// First existing path of a tool that Homebrew or the system may provide.
    /// The rclone Hugging Drive runs: its own build (scripts/build-rclone.sh), which adds
    /// --vfs-write-backlog. It is inside the app (Contents/Helpers), or in the checkout the code
    /// was built from (tests, development). Homebrew's rclone does not have the option.
    public static var rclone: String? {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/rclone").path
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(".build/rclone/rclone").path
        return [bundled, checkout].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public static func find(_ tool: String) -> String? {
        let candidates = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/usr/sbin", "/bin", "/sbin"]
        return candidates.map { "\($0)/\(tool)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
