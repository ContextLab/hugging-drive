import Foundation

/// How this copy compares with the newest version on GitHub.
public enum UpdateCheck: Equatable {
    case upToDate
    /// `main` has `behindBy` commits this copy lacks; `latest` is main's newest commit.
    case available(behindBy: Int, latest: String)
    /// No answer: offline, GitHub refused, or this copy was built from commits GitHub never got.
    case unknown(String)
}

/// Keeps the app current with its source on GitHub. The installer builds the app from a git
/// checkout on this Mac and stamps the commit and the checkout's folder into Info.plist
/// (HDCommit, HDSource); an update pulls that checkout, builds the new app beside the running
/// one, and swaps it in once the running one has quit.
public enum Updater {
    public static let repository = "ContextLab/hugging-drive"
    public static let branch = "main"

    public static func commit(of bundle: Bundle = .main) -> String? {
        (bundle.object(forInfoDictionaryKey: "HDCommit") as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    public static func source(of bundle: Bundle = .main) -> URL? {
        (bundle.object(forInfoDictionaryKey: "HDSource") as? String).flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
    }

    /// Reads GitHub's answer to "compare <this commit>...main".
    public static func parse(compare data: Data, statusCode: Int) -> UpdateCheck {
        if statusCode == 404 { return .unknown("GitHub does not have this copy's version (a build of unpublished changes).") }
        guard statusCode == 200,
              let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = answer["status"] as? String else {
            return .unknown("GitHub did not answer (HTTP \(statusCode)).")
        }
        let ahead = (answer["ahead_by"] as? NSNumber)?.intValue ?? 0
        switch status {
        case "identical", "behind": return .upToDate      // behind: this copy is newer than main
        case "ahead", "diverged" where ahead > 0:
            let latest = ((answer["commits"] as? [[String: Any]])?.last?["sha"] as? String) ?? ""
            return .available(behindBy: ahead, latest: latest)
        default: return .upToDate
        }
    }

    /// Ask GitHub whether `main` has commits that `commit` lacks. One unauthenticated request
    /// (GitHub allows 60 an hour per address; the app asks at launch and once a day).
    public static func check(commit: String, timeout: TimeInterval = 20) async -> UpdateCheck {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/compare/\(commit)...\(branch)") else {
            return .unknown("Bad version stamp.")
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("HuggingDrive", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
            return parse(compare: data, statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            return .unknown("Could not reach GitHub: \(error.localizedDescription)")
        }
    }

    /// The tools the build needs, wherever the app was opened from (Finder gives apps a bare PATH).
    static let path = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"

    /// Bring the checkout up to `main` and build the app into `<source>/dist`, while the running
    /// app and its drives carry on. Returns the built app, or the reason it could not.
    public static func build(source: URL, log: URL) -> Result<URL, DriveError> {
        let environment = ["PATH": path, "HOME": NSHomeDirectory()]
        var transcript = ""
        func step(_ tool: String, _ arguments: [String], timeout: TimeInterval) -> Bool {
            let result = Shell.run(tool, arguments, environment: environment, timeout: timeout)
            transcript += "$ \(([tool] + arguments).joined(separator: " "))\n\(result.output)\(result.error)\n"
            return result.succeeded
        }
        defer { try? transcript.write(to: log, atomically: true, encoding: .utf8) }
        guard step("/usr/bin/git", ["-C", source.path, "pull", "--ff-only", "--quiet", "origin", branch], timeout: 300) else {
            return .failure(.command("Could not fetch the new version (see \(log.path))."))
        }
        guard step("/bin/bash", [source.appendingPathComponent("scripts/build-app.sh").path], timeout: 1800) else {
            return .failure(.command("The new version did not build (see \(log.path))."))
        }
        let app = source.appendingPathComponent("dist/Hugging Drive.app")
        guard FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/MacOS/HuggingDrive").path) else {
            return .failure(.command("The build left no app behind (see \(log.path))."))
        }
        return .success(app)
    }

    /// A script that waits for process `pid` to end, puts `built` in place of `installed`
    /// (a copy beside it first, so a failure leaves the old app as it was), then runs `relaunch`.
    public static func finishScript(pid: Int32, built: URL, installed: URL, relaunch: [String]) -> String {
        func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let staged = installed.path + ".new"
        return """
            #!/bin/bash
            while kill -0 \(pid) 2>/dev/null; do sleep 0.5; done
            rm -rf \(quote(staged))
            /usr/bin/ditto \(quote(built.path)) \(quote(staged)) || exit 1
            rm -rf \(quote(installed.path)) && mv \(quote(staged)) \(quote(installed.path)) || exit 1
            \(relaunch.map(quote).joined(separator: " "))
            """
    }

    /// Start the finishing script on its own, so it outlives this app.
    @discardableResult
    public static func launchFinisher(pid: Int32, built: URL, installed: URL, relaunch: [String], folder: URL) -> Bool {
        let script = folder.appendingPathComponent("finish-update.sh")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try finishScript(pid: pid, built: built, installed: installed, relaunch: relaunch)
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
}
