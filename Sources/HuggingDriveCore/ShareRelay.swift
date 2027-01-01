import Foundation

/// How fast the backup share takes data, by how much is waiting to upload.
///
/// Time Machine writes far faster than a slow connection uploads, so something has to hold it
/// back. rclone can (`--vfs-write-backlog`), but there the wait is inside the write of the backup
/// disk: a flush stands still until enough has uploaded, and every call Samba makes on that disk
/// with it. "disk_free" took 178.70 s, the Mac dropped the share and the backup failed (RESULT 26,
/// 2026-12-27 19:33). So the share is slowed first, in front of Samba, where no disk waits.
/// rclone's limit stays behind it, for writes that do not come through the share.
public enum WriteBrake {
    /// Parts of rclone's write limit at which the share starts to slow, and at which it is slowest.
    /// The rest is room for what the Mac still holds in memory and writes in one flush.
    public static let startsAt = 0.5, slowestAt = 0.8
    public static let fastest = 100_000_000.0       // bytes a second, where slowing starts
    /// Never slower: the Mac may have 8 MB on the way (ShareServer.maxCredits), asks nothing more until
    /// some of it is answered, and drops a share that is silent for about 45 s. At this speed all 8 MB
    /// is answered within 20 s; at 200 kB/s other questions waited up to 28 s (test of 2026-12-27).
    /// A connection that uploads more slowly than this for hours still fills the queue to rclone's limit.
    public static let slowest = 400_000.0

    /// Bytes a second the share may take; nil means no limit. Between the two marks the speed falls
    /// by the same factor for each equal step, so it settles where as much comes in as goes out,
    /// whatever the connection does, with nothing to measure or set.
    public static func bytesPerSecond(waiting: Int64, limit: Int64) -> Double? {
        guard limit > 0 else { return nil }
        let full = Double(waiting) / Double(limit)
        guard full > startsAt else { return nil }
        let along = min(1, (full - startsAt) / (slowestAt - startsAt))
        return fastest * pow(slowest / fastest, along)
    }
}

/// Passes connections from the port Time Machine knows to the private port Samba listens on, and
/// passes on what the Mac writes no faster than `WriteBrake` allows.
///
/// Only write requests are held. Everything else (looking up a file, reading, asking for free space,
/// the Mac's "are you there") overtakes them: behind 8 MB of held writes such a question waited
/// 46.6 s for its answer in the test of 2026-12-27. SMB numbers its requests, and a server may
/// take them in any order; Samba already does, since it writes in the background. Writes keep
/// their order among themselves. But Samba takes no number past the credits it has granted, counted
/// from the oldest number it has not received, and closes the connection instead: with 8 writes of
/// 1 MB held, all 128 credits, the Mac's next request ended it (2026-12-27 23:20:40). Such a request
/// waits here until Samba's answers have granted enough (`Credits`). Otherwise the relay always reads what the Mac sends, so the Mac's send
/// never stops partway through a request (see ShareServer.maxCredits).
///
/// It also makes a flush real. Samba answers one after `fsync`, which on macOS leaves the data in the
/// drive's own memory, or here in the backup disk's: a power cut then loses what Time Machine was told
/// is stored. The answer is kept back until `flush` has put the backup disk's data on the Mac's disk.
///
/// And it keeps the Mac waiting. macOS gives up on a request after 120 s of being awake without an
/// answer (SMB_SEND_WAIT_TIMO in Apple's SMBClient), and on a share that says nothing for 45 s. With
/// the network gone a read takes as long as the network does; five that ended that way made macOS
/// mount the backup disk in an older state and write on (2026-12-29 00:02). So for each request that
/// waits, the Mac is told every `remindSeconds` that it takes longer (`Unanswered`).
final class ShareRelay {
    private let target: Int
    private let flush: () -> Bool
    private let listener: Int32
    private let lock = NSLock()
    private var open: Set<Int32> = []
    private var stopped = false
    private var activity: NSObjectProtocol?

    // The brake, under `lock`.
    private var limitRate: Double?
    private var free = false                        // never slow again: the share is about to stop
    private var balance = 0.0                       // bytes that may pass now; negative: owed
    private var refilled = DispatchTime.now().uptimeNanoseconds
    private var taken: Int64 = 0                    // all bytes ever taken from the Mac
    private var history: [(time: UInt64, taken: Int64, unsent: Int64)] = []

    /// macOS writes a file's changed data to its disk within about this many seconds. Until then it
    /// is in memory and rclone does not know of it, so what came in lately is counted as waiting,
    /// but once: what rclone has queued since then is part of it.
    static let settleSeconds = 30.0

    /// `flush` puts all that Samba has synced on the disk; false if it could not.
    init(port: Int, target: Int, receiveBuffer: Int, flush: @escaping () -> Bool) throws {
        self.target = target
        self.flush = flush
        listener = socket(AF_INET, SOCK_STREAM, 0)
        guard listener >= 0 else { throw DriveError.command("The backup share could not open a socket.") }
        Self.set(listener, SOL_SOCKET, SO_REUSEADDR, 1)
        // Connections inherit it, and its size matters: see ShareServer.receiveBufferBytes.
        Self.set(listener, SOL_SOCKET, SO_RCVBUF, Int32(receiveBuffer))
        let bound = Self.withAddress(port) { bind(listener, $0, $1) }
        guard bound == 0, listen(listener, 64) == 0 else {
            close(listener)
            throw DriveError.command("Port \(port) on this Mac is in use by another program, so the backup share cannot start.")
        }
        // The app usually has no window open; macOS would slow it down, and the share with it.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                         reason: "Backup share")
        start { [weak self, listener] in
            while true {
                let client = accept(listener, nil, nil)
                if client < 0 {
                    if errno == EINTR || errno == ECONNABORTED { continue }
                    guard let self, !self.lock.withLock({ self.stopped }) else { return }
                    usleep(200_000)                 // out of descriptors, say: not for good
                    continue
                }
                guard let self else { close(client); return }
                self.connect(client)
            }
        }
    }

    func stop() {
        lock.withLock {
            guard !stopped else { return }
            stopped = true
            shutdown(listener, SHUT_RDWR)
            close(listener)
            for descriptor in open { shutdown(descriptor, SHUT_RDWR) }   // their pumps end and close them
        }
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    deinit { stop() }

    /// Fit the speed to what waits to upload now. Call every few seconds. Returns the speed set.
    @discardableResult
    func hold(unsent: Int64, limit: Int64, lowSpace: Bool = false) -> Double? {
        lock.withLock {
            guard !free else { return nil }
            let now = DispatchTime.now().uptimeNanoseconds
            history.append((now, taken, unsent))
            while history.count > 1, Double(now - history[1].time) >= Self.settleSeconds * 1e9 { history.removeFirst() }
            let waiting = max(unsent, history[0].unsent + taken - history[0].taken)
            refill(now)
            limitRate = lowSpace ? WriteBrake.slowest : WriteBrake.bytesPerSecond(waiting: waiting, limit: limit)
            return limitRate
        }
    }

    /// No limit until the next `hold`, or `forGood`.
    func letPass(forGood: Bool) {
        lock.withLock {
            limitRate = nil
            history = []
            if forGood { free = true }
        }
    }

    // MARK: - Connections

    private func connect(_ client: Int32) {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        guard server >= 0, Self.withAddress(target, { Darwin.connect(server, $0, $1) }) == 0 else {
            if server >= 0 { close(server) }
            close(client)
            return
        }
        for descriptor in [client, server] {
            Self.set(descriptor, IPPROTO_TCP, TCP_NODELAY, 1)
            Self.set(descriptor, SOL_SOCKET, SO_NOSIGPIPE, 1)
        }
        let accepted = lock.withLock { () -> Bool in
            guard !stopped else { return false }
            open.formUnion([client, server])
            return true
        }
        guard accepted else { close(client); close(server); return }
        let pumps = DispatchGroup()
        pumps.enter(); pumps.enter()
        let credits = Credits(), unanswered = Unanswered()
        start { self.requests(from: client, to: server, credits, unanswered); pumps.leave() }
        start { self.answers(from: server, to: client, credits, unanswered); pumps.leave() }
        // Closed only when neither pump uses them, or a new connection could get the same number.
        pumps.notify(queue: .global()) {
            self.lock.withLock { self.open.subtract([client, server]) }
            close(client); close(server)
        }
    }

    /// Pass on Samba's answers, and note the credits each grants before the Mac can use them.
    private func answers(from source: Int32, to sink: Int32, _ credits: Credits, _ unanswered: Unanswered) {
        let size = 262_144
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        let flushed = Flushed()
        let sending = NSLock()                      // one whole message at a time
        let ended = DispatchSemaphore(value: 0)
        start {
            while let answers = flushed.next() {    // one flush serves all that came before it
                guard self.flush(), sending.withLock({
                    answers.allSatisfy { answer in
                        var answer = answer
                        unanswered.answered(&answer, at: 4)
                        return answer.withUnsafeBytes { Self.sendAll(sink, $0) }
                    }
                }) else {
                    // Not stored: never say it is. Without an answer the Mac takes it as failed.
                    shutdown(source, SHUT_RDWR); shutdown(sink, SHUT_RDWR)
                    break
                }
            }
            ended.signal()
        }
        start {
            while unanswered.wait(seconds: Self.remindSeconds / 3) {
                // Under `sending`, so that no reminder follows the answer it is about.
                guard sending.withLock({
                    unanswered.reminders(after: Self.remindSeconds).allSatisfy { $0.withUnsafeBytes { Self.sendAll(sink, $0) } }
                }) else { break }                   // the Mac is gone; the pumps notice too
            }
            ended.signal()
        }
        defer {
            buffer.deallocate()
            credits.end()
            shutdown(source, SHUT_RDWR); shutdown(sink, SHUT_RDWR)
            flushed.end()
            unanswered.end()
            ended.wait(); ended.wait()              // they use `sink`
        }
        func pass(_ count: Int) -> Bool {
            var left = count
            while left > 0 {
                let n = recv(source, buffer, min(left, size), 0)
                if n < 0 && errno == EINTR { continue }
                guard n > 0, Self.sendAll(sink, UnsafeRawBufferPointer(start: buffer, count: n)) else { return false }
                left -= n
            }
            return true
        }
        while true {
            var start = [UInt8](repeating: 0, count: 4)
            guard Self.receive(source, &start, from: 0) else { return }
            var left = Int(start[1]) << 16 | Int(start[2]) << 8 | Int(start[3])
            if left <= Self.smallAnswer {           // every answer to a flush is
                start.append(contentsOf: repeatElement(0, count: left))
                guard Self.receive(source, &start, from: 4) else { return }
                for at in Self.headers(start) { credits.grant(Self.number(start, at + 14, 2)) }
                if Self.isFlushed(start) { flushed.add(start); continue }
                guard sending.withLock({
                    unanswered.answered(&start, at: 4)
                    return start.withUnsafeBytes { Self.sendAll(sink, $0) }
                }) else { return }
                continue
            }
            sending.lock(); defer { sending.unlock() }
            guard start.withUnsafeBytes({ Self.sendAll(sink, $0) }) else { return }
            // One message can hold several answers, each with its own header.
            while left >= Self.headerBytes {
                var header = [UInt8](repeating: 0, count: Self.headerBytes)
                guard Self.receive(source, &header, from: 0) else { return }
                left -= header.count
                let plain = Self.isPlain(header, at: 0)
                if plain {
                    credits.grant(Self.number(header, 14, 2))
                    unanswered.answered(&header, at: 0)
                }
                guard header.withUnsafeBytes({ Self.sendAll(sink, $0) }) else { return }
                let next = plain ? Int(Self.number(header, 20, 4)) : 0
                guard next >= Self.headerBytes, next - Self.headerBytes <= left else { break }
                guard pass(next - Self.headerBytes) else { return }
                left -= next - Self.headerBytes
            }
            guard pass(left) else { return }
        }
    }

    private static let headerBytes = 64
    private static let smallAnswer = 4096
    /// Well under the 45 s of silence after which the Mac drops the share.
    static let remindSeconds = 15.0

    /// Where each header in a message starts.
    private static func headers(_ message: [UInt8]) -> [Int] {
        var at = 4, found: [Int] = []
        while isPlain(message, at: at) {
            found.append(at)
            let next = Int(number(message, at + 20, 4))
            guard next >= headerBytes else { break }
            at += next
        }
        return found
    }

    /// Samba's answer that a flush (command 7) succeeded, alone or among other answers. Not its note
    /// that the flush takes longer (status 0x103), nor a failure.
    static func isFlushed(_ message: [UInt8]) -> Bool {
        headers(message).contains { number(message, $0 + 12, 2) == 7 && number(message, $0 + 8, 4) == 0 }
    }

    /// The Mac's requests that have no answer yet, on one connection, and what it is told meanwhile:
    /// that the request takes longer (an answer with status STATUS_PENDING, SMB2's own way, at which
    /// macOS starts its count again). The real answer must then be marked as belonging to that.
    /// Not for signed requests, whose answers cannot be marked without breaking the signature (this
    /// share's are not signed). Of several requests in one message (macOS opens a file that way) the
    /// first stands for all: Samba answers them together, and the Mac counts from the first. Left out,
    /// an open that took 73 s cost a whole backup in its last step (2027-01-01 11:33:03).
    private final class Unanswered {
        private struct Request { var header: [UInt8], since: UInt64, told = false, asyncID: UInt64 }
        private let condition = NSCondition()
        private var open: [UInt64: Request] = [:]
        private var over = false
        /// Create, close, flush, read, write, lock, control, list, and get and set information. Not
        /// signing in, nor "tell me of changes", which has no answer until there is one.
        private static let commands: Set<UInt64> = [5, 6, 7, 8, 9, 10, 11, 14, 16, 17]
        private static let async: UInt64 = 2, signed: UInt64 = 8, pending: UInt64 = 0x103

        func asked(_ request: [UInt8]) {
            guard isPlain(request, at: 4), Self.commands.contains(number(request, 16, 2)),
                  number(request, 20, 4) & (Self.async | Self.signed) == 0 else { return }
            let id = number(request, 28, 8)
            condition.lock(); defer { condition.unlock() }
            // The high bit keeps clear of the ids Samba gives.
            open[id] = Request(header: Array(request[4..<(4 + headerBytes)]), since: DispatchTime.now().uptimeNanoseconds,
                               asyncID: 1 << 62 | id)
        }

        /// An answer from Samba, header at `at`, about to be passed on: note it, and mark it if needed.
        func answered(_ message: inout [UInt8], at: Int) {
            guard isPlain(message, at: at) else { return }
            condition.lock(); defer { condition.unlock() }
            let id = number(message, at + 24, 8), flags = number(message, at + 16, 4)
            guard var request = open[id] else { return }
            if number(message, at + 8, 4) == Self.pending, flags & Self.async != 0 {
                // Samba says itself that it takes longer, once: go on in its name.
                request.asyncID = number(message, at + 32, 8)
                request.since = DispatchTime.now().uptimeNanoseconds
                open[id] = request
                return
            }
            open[id] = nil
            guard request.told, flags & Self.async == 0 else { return }
            put(flags | Self.async, in: &message, at + 16, 4)
            put(request.asyncID, in: &message, at + 32, 8)
        }

        /// What to tell the Mac now: a message for each request that has waited so long since it was
        /// made, or since the last one. `uptimeNanoseconds` stands still while the Mac sleeps, as the
        /// Mac's own count does.
        func reminders(after seconds: Double) -> [[UInt8]] {
            condition.lock(); defer { condition.unlock() }
            let now = DispatchTime.now().uptimeNanoseconds
            return open.filter { Double(now - $0.value.since) >= seconds * 1e9 }.sorted { $0.key < $1.key }.map { id, request in
                open[id]!.since = now
                open[id]!.told = true
                var header = request.header
                put(Self.pending, in: &header, 8, 4)
                put(0, in: &header, 14, 2)                  // no credits: they come with the answer
                put(1 | Self.async, in: &header, 16, 4)     // 1: an answer
                put(0, in: &header, 20, 4)
                put(request.asyncID, in: &header, 32, 8)
                let body: [UInt8] = [9, 0, 0, 0, 0, 0, 0, 0, 0]
                return [0, 0, 0, UInt8(header.count + body.count)] + header + body
            }
        }

        /// Sleep; false once the connection has ended.
        func wait(seconds: Double) -> Bool {
            condition.lock(); defer { condition.unlock() }
            let until = Date().addingTimeInterval(seconds)
            while !over, condition.wait(until: until) {}
            return !over
        }
        func end() { condition.lock(); over = true; condition.broadcast(); condition.unlock() }

        private func put(_ value: UInt64, in message: inout [UInt8], _ at: Int, _ count: Int) {
            for i in 0..<count { message[at + i] = UInt8(truncatingIfNeeded: value >> (8 * UInt64(i))) }
        }
    }

    /// Answers to flushes, kept until the disk has been flushed.
    private final class Flushed {
        private let condition = NSCondition()
        private var answers: [[UInt8]] = []
        private var over = false

        func add(_ answer: [UInt8]) { condition.lock(); answers.append(answer); condition.signal(); condition.unlock() }
        func next() -> [[UInt8]]? {
            condition.lock(); defer { condition.unlock() }
            while answers.isEmpty && !over { condition.wait() }
            guard !over else { return nil }
            defer { answers = [] }
            return answers
        }
        func end() { condition.lock(); over = true; condition.signal(); condition.unlock() }
    }

    /// An SMB2 header that is not encrypted: 0xFE "SMB".
    private static func isPlain(_ bytes: [UInt8], at start: Int) -> Bool {
        bytes.count >= start + headerBytes && bytes[start..<(start + 4)].elementsEqual([0xFE, 0x53, 0x4D, 0x42])
    }

    private static func number(_ bytes: [UInt8], _ start: Int, _ count: Int) -> UInt64 {
        bytes[start..<(start + count)].reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }

    /// The highest number a message uses, over all requests in it. A request of more than 64 KB uses
    /// one number for each 64 KB (its credit charge). A cancellation (command 12) uses the number of
    /// the request it cancels, so it needs no credit.
    static func lastNumber(_ message: [UInt8]) -> UInt64? {
        var last: UInt64?
        for at in headers(message) where number(message, at + 12, 2) != 12 {
            let used = number(message, at + 24, 8).addingReportingOverflow(max(1, number(message, at + 6, 2)) - 1)
            if !used.overflow { last = max(last ?? 0, used.partialValue) }
        }
        return last
    }

    /// The numbers Samba takes on one connection: as many as it has granted, from 0. It grants the
    /// first itself, the others in its answers.
    private final class Credits {
        private let condition = NSCondition()
        private var granted: UInt64 = 1, over = false, trusted = true

        func grant(_ count: UInt64) {
            condition.lock(); granted &+= count; condition.broadcast(); condition.unlock()
        }
        func end() { condition.lock(); over = true; condition.broadcast(); condition.unlock() }

        /// Return once `number` is granted. If nothing is granted for `patience` seconds although no
        /// write is held, this count is wrong or the Mac's is: then leave it to Samba from now on.
        func wait(for number: UInt64, patience: TimeInterval = 5, held: () -> Bool) {
            condition.lock(); defer { condition.unlock() }
            var deadline = Date().addingTimeInterval(patience), seen = granted
            while trusted && !over && number >= granted {
                if held() || granted != seen { deadline = Date().addingTimeInterval(patience); seen = granted }
                if Date() >= deadline { trusted = false; return }
                condition.wait(until: Date().addingTimeInterval(0.25))
            }
        }
    }

    /// Read the Mac's requests one by one, each after its length (4 bytes, the first of them 0).
    private func requests(from source: Int32, to sink: Int32, _ credits: Credits, _ unanswered: Unanswered) {
        let held = Held()
        let sending = NSLock()                      // one whole request at a time
        let ended = DispatchSemaphore(value: 0)
        start {
            while let write = held.next() {
                self.waitForTurn(write.count)
                guard sending.withLock({ write.withUnsafeBytes { Self.sendAll(sink, $0) } }) else {
                    shutdown(source, SHUT_RDWR); shutdown(sink, SHUT_RDWR)
                    break
                }
                held.sent()
            }
            ended.signal()
        }
        defer {
            shutdown(source, SHUT_RDWR); shutdown(sink, SHUT_RDWR)
            held.end()
            ended.wait()                            // it uses `sink`
        }
        while true {
            var size = [UInt8](repeating: 0, count: 4)
            guard Self.receive(source, &size, from: 0) else { return }
            let length = Int(size[1]) << 16 | Int(size[2]) << 8 | Int(size[3])
            guard size[0] == 0 else { return }      // not SMB: end it, as Samba does
            // Made at its full length: growing one by 1 MB of zeros took 170 ms in a debug build.
            var request = [UInt8](repeating: 0, count: 4 + length)
            request.replaceSubrange(0..<4, with: size)
            guard Self.receive(source, &request, from: 4) else { return }
            unanswered.asked(request)               // from here on, however long it is held
            if let last = Self.lastNumber(request) { credits.wait(for: last) { held.any } }
            if Self.isWrite(request), held.add(request, whenIdle: { self.lock.withLock { self.limitRate != nil } }) { continue }
            lock.withLock { taken += Int64(request.count) }
            guard sending.withLock({ request.withUnsafeBytes { Self.sendAll(sink, $0) } }) else { return }
        }
    }

    /// One plain SMB2 WRITE request: after the length, 0xFE "SMB"; command 9 at 12; no further
    /// request in the same message (offset 20).
    static func isWrite(_ request: [UInt8]) -> Bool {
        request.count > 4 + 64 && request[4..<8].elementsEqual([0xFE, 0x53, 0x4D, 0x42])
            && request[16] == 9 && request[17] == 0 && request[24..<28].allSatisfy { $0 == 0 }
    }

    /// Writes waiting for their turn, in order. At most what the Mac's credits allow: 8 MB.
    private final class Held {
        private let condition = NSCondition()
        private var writes: [[UInt8]] = []
        private var busy = false, over = false

        /// Queue it if others wait, or if `whenIdle` says writes are held now; false: send it directly.
        func add(_ write: [UInt8], whenIdle: () -> Bool) -> Bool {
            condition.lock(); defer { condition.unlock() }
            guard busy || !writes.isEmpty || whenIdle() else { return false }
            writes.append(write)
            condition.signal()
            return true
        }
        func next() -> [UInt8]? {
            condition.lock(); defer { condition.unlock() }
            while writes.isEmpty && !over { condition.wait() }
            guard !over else { return nil }
            busy = true
            return writes.removeFirst()
        }
        var any: Bool { condition.lock(); defer { condition.unlock() }; return busy || !writes.isEmpty }
        func sent() { condition.lock(); busy = false; condition.unlock() }
        func end() { condition.lock(); over = true; condition.signal(); condition.unlock() }
    }

    private static func receive(_ source: Int32, _ bytes: inout [UInt8], from start: Int) -> Bool {
        bytes.withUnsafeMutableBytes { buffer in
            var at = start
            while at < buffer.count {
                let n = recv(source, buffer.baseAddress! + at, buffer.count - at, 0)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return false }
                at += n
            }
            return true
        }
    }

    private static func sendAll(_ sink: Int32, _ bytes: UnsafeRawBufferPointer) -> Bool {
        var sent = 0
        while sent < bytes.count {
            let n = send(sink, bytes.baseAddress! + sent, bytes.count - sent, 0)
            if n < 0 && errno == EINTR { continue }
            guard n > 0 else { return false }
            sent += n
        }
        return true
    }

    // MARK: - The brake

    /// call with `lock` held
    private func refill(_ now: UInt64) {
        defer { refilled = now }
        guard let rate = limitRate else { balance = 0; return }
        balance = min(balance + Double(now - refilled) / 1e9 * rate, rate / 10)
    }

    private func waitForTurn(_ count: Int) {
        while true {
            let wait = lock.withLock { () -> Double in
                refill(DispatchTime.now().uptimeNanoseconds)
                if limitRate == nil || balance >= 0 || stopped {
                    balance -= Double(count)
                    taken += Int64(count)
                    return 0
                }
                return min(0.25, -balance / limitRate!)     // short, so that a new speed counts at once
            }
            if wait <= 0 { return }
            usleep(UInt32(wait * 1e6) + 100)
        }
    }

    // MARK: - Sockets

    private func start(_ body: @escaping () -> Void) {
        let thread = Thread(block: body)
        thread.qualityOfService = .userInitiated
        thread.name = "Backup share"
        thread.start()
    }

    private static func set(_ descriptor: Int32, _ level: Int32, _ name: Int32, _ value: Int32) {
        var value = value
        setsockopt(descriptor, level, name, &value, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func withAddress<T>(_ port: Int, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = in_port_t(port).bigEndian
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }
}
