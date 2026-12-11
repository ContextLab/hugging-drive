import Foundation

/// Time left for work done at a steady rate, from the rate seen since a starting point.
public struct RateEstimate: Equatable {
    public private(set) var start: Date
    public private(set) var startDone: Int
    /// Seconds of progress needed before a rate is trusted.
    public static let warmUp: TimeInterval = 10

    public init(at start: Date, done: Int) { self.start = start; self.startDone = done }

    /// A count that has gone backwards means the work began again: measure from here.
    public mutating func restartIfBehind(at now: Date, done: Int) {
        if done < startDone { start = now; startDone = done }
    }

    /// Seconds left, or nil while there is not yet a rate to go by.
    public func secondsRemaining(at now: Date, done: Int, total: Int) -> TimeInterval? {
        if done >= total { return 0 }
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= Self.warmUp, done > startDone else { return nil }
        let rate = Double(done - startDone) / elapsed
        return Double(total - done) / rate
    }

    /// "5 hr, 37 min", "2 min, 5 sec" or "less than a minute". With no estimate, say nothing
    /// about time at all rather than "estimating".
    public static func text(seconds: TimeInterval) -> String {
        if seconds < 60 { return "less than a minute" }
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        formatter.calendar = calendar
        formatter.unitsStyle = .short
        formatter.allowedUnits = [.day, .hour, .minute, .second]
        formatter.maximumUnitCount = 2
        return formatter.string(from: seconds.rounded()) ?? "less than a minute"
    }
}

/// What Time Machine itself reports about the backup running now (`tmutil status`).
public struct TimeMachineStatus: Equatable {
    public var running = false
    public var phase: String?
    /// A full check of the backup disk is running (`fsck_apfs -n`). Time Machine names both that
    /// and the minutes it spends opening the disk after its quick check (`fsck_apfs -q`, 0.1 s)
    /// "HealthCheckFsck"; only the full check takes hours (7 h on 2026-12-10 from a cold cache).
    public var fullCheck = false
    public var destinationID: String?
    public var fraction: Double?          // 0...1, only while copying
    public var secondsRemaining: Double?
    public var bytes: Int64?
    public var totalBytes: Int64?
    public var files: Int?
    public var totalFiles: Int?

    public init() {}

    /// Reads the property-list-like text `tmutil status` prints. Values inside its
    /// `Progress = { ... }` block are the copy's progress; others describe the session.
    public init(parsing text: String) {
        var inProgress = false
        var progress: [String: String] = [:], top: [String: String] = [:]
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("Progress =") { inProgress = true; continue }
            if inProgress && line.hasPrefix("}") { inProgress = false; continue }
            guard let equals = line.range(of: " = ") else { continue }
            let key = line[..<equals.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            let value = line[equals.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " ;\""))
            if inProgress { progress[key] = value } else { top[key] = value }
        }
        running = top["Running"] == "1"
        guard running else { return }
        phase = top["BackupPhase"]
        destinationID = top["DestinationID"]
        if let percent = progress["Percent"].flatMap(Double.init), percent >= 0 { fraction = min(1, percent) }
        if let left = progress["TimeRemaining"].flatMap(Double.init), left >= 0 { secondsRemaining = left }
        bytes = progress["bytes"].flatMap { Int64($0) }
        totalBytes = progress["totalBytes"].flatMap { Int64($0) }
        files = progress["files"].flatMap { Int($0) }
        totalFiles = progress["totalFiles"].flatMap { Int($0) }
    }

    public static func current() -> TimeMachineStatus {
        var status = TimeMachineStatus(parsing: Shell.run("/usr/bin/tmutil", ["status"], timeout: 10).output)
        if status.phase == "HealthCheckFsck" {
            status.fullCheck = fullCheckRunning(processes: Shell.run("/bin/ps", ["-axo", "args="], timeout: 10).output)
        }
        return status
    }

    /// Whether `ps -axo args=` lists a full disk check: fsck_apfs with -n (the quick one is -q).
    public static func fullCheckRunning(processes: String) -> Bool {
        processes.split(separator: "\n").contains { line in
            let words = line.split(separator: " ")
            return words.first.map { $0.hasSuffix("/fsck_apfs") } == true && words.contains("-n")
        }
    }

    /// Time Machine's phase in plain words.
    public var phaseLabel: String {
        switch phase {
        case "Starting": return "Starting"
        case "HealthCheckFsck" where fullCheck: return "Checking the whole backup disk (this can take hours)"
        case "HealthCheckFsck": return "Opening the backup disk"
        case "HealthCheckCopyHFSMeta": return "Checking the backup disk"
        case "MountingBackupVol", "MountingBackupVolForHealthCheck", "MountingDiskImage": return "Opening the backup disk"
        case "PreparingSourceVolumes": return "Preparing"
        case "FindingChanges", "FindingBackupVol", "SizingChanges": return "Finding changes"
        case "Copying": return "Copying files"
        case "Finishing", "ThinningPostBackup", "ThinningPreBackup", "DeletingOldBackups": return "Finishing"
        case "Stopping": return "Stopping"
        case let other?: return other
        case nil: return "Backing up"
        }
    }
}
