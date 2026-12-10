import XCTest
@testable import HuggingDriveCore

/// Updating from GitHub, for real: GitHub's own answers about this repository's commits, and
/// the finishing script swapping a real folder once a real process has ended.
final class UpdaterTests: XCTestCase {
    /// A commit of this repository from 2026-12-09, long since followed by others on main.
    static let oldCommit = "81723bf"

    func testGitHubSaysWhetherThisVersionIsBehind() async throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let old = Shell.run("/usr/bin/git", ["-C", root.path, "rev-parse", Self.oldCommit]).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(old.count, 40)
        guard case .available(let behind, let latest) = await Updater.check(commit: old) else {
            return XCTFail("an old commit should be offered an update")
        }
        XCTAssertGreaterThanOrEqual(behind, 16)
        // GitHub's newest commit on main is the one it names.
        let remote = Shell.run("/usr/bin/git", ["ls-remote", "https://github.com/\(Updater.repository).git", "refs/heads/main"])
            .output.split(separator: "\t").first.map(String.init) ?? ""
        XCTAssertEqual(remote.count, 40)
        XCTAssertEqual(latest, remote)
        let current = await Updater.check(commit: remote)
        XCTAssertEqual(current, .upToDate)

        // A commit GitHub never received: no offer, and a reason.
        guard case .unknown(let reason) = await Updater.check(commit: String(repeating: "0123456789", count: 4)) else {
            return XCTFail("an unknown commit should not be offered an update")
        }
        XCTAssertTrue(reason.contains("unpublished"), reason)
        XCTAssertEqual(Updater.parse(compare: Data("rate limited".utf8), statusCode: 403),
                       .unknown("GitHub did not answer (HTTP 403)."))
    }

    func testNewVersionReplacesTheOldOnlyAfterTheAppHasQuit() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("hd-update-\(UUID().uuidString.prefix(8))/It's an app folder")
        let installed = folder.appendingPathComponent("Hugging Drive.app")
        let built = folder.appendingPathComponent("dist/Hugging Drive.app")
        let manager = FileManager.default
        defer { try? manager.removeItem(at: folder.deletingLastPathComponent()) }
        for (app, text) in [(installed, "old"), (built, "new")] {
            try manager.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
            try text.write(to: app.appendingPathComponent("Contents/MacOS/HuggingDrive"), atomically: true, encoding: .utf8)
        }
        let running = Process()                        // stands in for the app that is quitting
        running.executableURL = URL(fileURLWithPath: "/bin/sleep")
        running.arguments = ["3"]
        try running.run()
        let reopened = folder.appendingPathComponent("reopened")
        XCTAssertTrue(Updater.launchFinisher(pid: running.processIdentifier, built: built, installed: installed,
                                             relaunch: ["/usr/bin/touch", reopened.path], folder: folder))
        let binary = installed.appendingPathComponent("Contents/MacOS/HuggingDrive")
        sleep(1)
        XCTAssertEqual(try String(contentsOf: binary), "old", "replaced while the app was still running")
        XCTAssertFalse(manager.fileExists(atPath: reopened.path))
        running.waitUntilExit()
        let deadline = Date().addingTimeInterval(20)
        while !manager.fileExists(atPath: reopened.path) && Date() < deadline { usleep(200_000) }
        XCTAssertEqual(try String(contentsOf: binary), "new")
        XCTAssertTrue(manager.fileExists(atPath: reopened.path))
        XCTAssertFalse(manager.fileExists(atPath: installed.path + ".new"))
    }

    func testABuildThatCannotFetchSaysSoAndKeepsATranscript() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hd-nobuild-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = folder.appendingPathComponent("update.log")
        guard case .failure(let error) = Updater.build(source: folder, log: log) else { return XCTFail("built from nothing") }
        XCTAssertTrue(error.localizedDescription.contains("Could not fetch"), error.localizedDescription)
        XCTAssertTrue(try String(contentsOf: log).contains("git -C"))
    }
}
