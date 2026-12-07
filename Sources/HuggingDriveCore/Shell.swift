import Foundation

/// Result of running a command-line tool to completion.
public struct ShellResult {
    public let status: Int32
    public let output: String
    public let error: String
    public var succeeded: Bool { status == 0 }
}

public enum Shell {
    /// Run `executable` with `arguments`, optionally feeding `input` on stdin, and wait.
    /// Output is read on background queues so a chatty tool cannot fill a pipe and hang.
    @discardableResult
    public static func run(_ executable: String, _ arguments: [String],
                           input: String? = nil,
                           environment: [String: String]? = nil) -> ShellResult {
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
        do { try process.run() } catch {
            return ShellResult(status: -1, output: "", error: "\(error.localizedDescription)")
        }
        group.enter()
        DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        group.enter()
        DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        if let input {
            stdin.fileHandleForWriting.write(Data(input.utf8))
            try? stdin.fileHandleForWriting.close()
        }
        process.waitUntilExit()
        group.wait()
        return ShellResult(status: process.terminationStatus,
                           output: String(decoding: outData, as: UTF8.self),
                           error: String(decoding: errData, as: UTF8.self))
    }

    /// First existing path of a tool that Homebrew or the system may provide.
    public static func find(_ tool: String) -> String? {
        let candidates = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/usr/sbin", "/bin", "/sbin"]
        return candidates.map { "\($0)/\(tool)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
