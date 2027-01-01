import XCTest
@testable import HuggingDriveCore

/// Real processes that really end by a signal or by themselves; "opening the app" writes a file.
final class CrashWatchTests: XCTestCase {
    private var folder: URL!
    private var opened: URL { folder.appendingPathComponent("it's opened") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("crash-watch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func program() throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["60"]
        try process.run()
        return process
    }

    private func opens(within seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if FileManager.default.fileExists(atPath: opened.path) { return true }
            usleep(100_000)
        }
        return false
    }

    /// 2026-12-24 16:28: the app ended with SIGSEGV and nothing opened it again.
    func testAnAppThatCrashedIsOpenedAgain() throws {
        for signal in [SIGSEGV, SIGABRT, SIGKILL] {
            try? FileManager.default.removeItem(at: opened)
            let app = try program()
            let watch = CrashWatch(folder: folder)
            XCTAssertTrue(watch.start(pid: app.processIdentifier, reopen: ["/usr/bin/touch", opened.path]))
            XCTAssertFalse(opens(within: 2), "opened while the app was still running")
            kill(app.processIdentifier, signal)
            app.waitUntilExit()
            XCTAssertEqual(app.terminationReason, .uncaughtSignal)
            XCTAssertTrue(opens(within: 10), "not opened again after signal \(signal)")
        }
    }

    func testAnAppThatQuitStaysClosed() throws {
        let app = try program()
        let watch = CrashWatch(folder: folder)
        XCTAssertTrue(watch.start(pid: app.processIdentifier, reopen: ["/usr/bin/touch", opened.path]))
        watch.quitting()
        kill(app.processIdentifier, SIGTERM)
        app.waitUntilExit()
        XCTAssertFalse(opens(within: 5))
    }

    func testAnAppThatKeepsCrashingIsLeftClosed() throws {
        let watch = CrashWatch(folder: folder)
        let now = Int(Date().timeIntervalSince1970)
        // Two recent and one from long ago: one more try is left, then none.
        try "\(now - 5000)\n\(now - 60)\n\(now - 30)\n".write(to: watch.history, atomically: true, encoding: .utf8)
        for expected in [true, false] {
            try? FileManager.default.removeItem(at: opened)
            let app = try program()
            XCTAssertTrue(watch.start(pid: app.processIdentifier, reopen: ["/usr/bin/touch", opened.path]))
            kill(app.processIdentifier, SIGSEGV)
            app.waitUntilExit()
            XCTAssertEqual(opens(within: expected ? 10 : 5), expected)
        }
    }

    func testTheAppIsOpenedWithoutItsWindow() {
        XCTAssertEqual(CrashWatch.openCommand(bundle: URL(fileURLWithPath: "/Applications/Hugging Drive.app")),
                       ["/usr/bin/open", "-g", "-a", "/Applications/Hugging Drive.app", "--args", "--background"])
    }
}
