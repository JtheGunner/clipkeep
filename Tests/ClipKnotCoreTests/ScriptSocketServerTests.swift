import ClipKnotWire
import Darwin
import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ScriptSocketServerTests {
    private struct Fixture {
        let database: TemporaryDatabase
        let directory: URL
        let socketURL: URL
        let server: ScriptSocketServer
        let store: ContentStore
        let handler: ScriptCommandHandler

        /// Uses a short directory under `/tmp` so the normal tests stay below the socket path limit.
        init(
            timeout: TimeInterval = 5, nestedDirectories: [String] = [],
            isEnabled: @escaping @Sendable () -> Bool = { true }
        ) throws {
            database = try TemporaryDatabase()
            let root = URL(fileURLWithPath: "/tmp/ck-\(UUID().uuidString.prefix(8))")
            directory = nestedDirectories.reduce(root) {
                $0.appendingPathComponent($1, isDirectory: true)
            }
            socketURL = directory.appendingPathComponent("run", isDirectory: true)
                .appendingPathComponent("s.sock")
            let opened = try database.open()
            store = ContentStore(database: opened)
            handler = ScriptCommandHandler(
                database: opened, search: SearchService(database: opened),
                filters: { [CustomFilter]() }, pipeline: CapturePipeline(store: store),
                clipboard: RecordingScriptClipboard())
            server = ScriptSocketServer(
                socketURL: socketURL, handler: handler, requestTimeoutSeconds: timeout,
                isEnabled: isEnabled)
        }

        var rootDirectory: URL {
            var url = directory
            while url.deletingLastPathComponent().path != "/tmp" {
                url = url.deletingLastPathComponent()
            }
            return url
        }

        func remove() {
            server.stop()
            database.remove()
            try? FileManager.default.removeItem(at: rootDirectory)
        }
    }

    private func mode(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? Int ?? -1) & 0o777
    }

    @Test func serverAnswersOneRequestPerConnection() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        try client.send(try ScriptFraming.encode(ScriptRequest.filters))
        let reply = try #require(client.readReply())
        #expect(reply == .filters([]))
        // The server closes after the one reply.
        let rest = client.readUntilClosed()
        #expect(rest.data.isEmpty)
        #expect(rest.sawClose)
    }

    @Test func socketAndDirectoryHavePrivateModes() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()

        #expect(try mode(fixture.socketURL) == 0o600)
        #expect(try mode(fixture.socketURL.deletingLastPathComponent()) == 0o700)
    }

    @Test func existingDirectoryIsTightenedToPrivateMode() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let runDirectory = fixture.socketURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: runDirectory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o755])
        #expect(try mode(runDirectory) == 0o755)

        try fixture.server.start()

        #expect(try mode(runDirectory) == 0o700)
    }

    @Test func regularFileAtThePathIsKeptAndStartFails() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let runDirectory = fixture.socketURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: runDirectory, withIntermediateDirectories: true)
        try Data("precious".utf8).write(to: fixture.socketURL)

        #expect(throws: ScriptSocketServer.StartError.pathOccupied) {
            try fixture.server.start()
        }
        #expect(try Data(contentsOf: fixture.socketURL) == Data("precious".utf8))
    }

    @Test func liveServerAtThePathIsNotReplaced() throws {
        let first = try Fixture()
        defer { first.remove() }
        try first.server.start()
        let second = ScriptSocketServer(
            socketURL: first.socketURL, handler: first.handler)

        #expect(throws: ScriptSocketServer.StartError.alreadyRunning) {
            try second.start()
        }
        // The first server still answers on its socket, and stopping the failed one changes nothing.
        second.stop()
        let client = try TestSocketClient(connectingTo: first.socketURL)
        defer { client.close() }
        try client.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(client.readReply() == .filters([]))
    }

    @Test func stopKeepsASocketFileThatBelongsToSomeoneElse() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()
        // Another process replaces the file after this server bound it.
        try FileManager.default.removeItem(at: fixture.socketURL)
        let other = try TestSocketClient.bindWithoutListening(at: fixture.socketURL)
        defer { Darwin.close(other) }

        fixture.server.stop()

        #expect(FileManager.default.fileExists(atPath: fixture.socketURL.path))
    }

    @Test func staleSocketFileIsReplaced() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        let runDirectory = fixture.socketURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: runDirectory, withIntermediateDirectories: true)
        // A crashed run leaves a bound socket file with nobody listening.
        let stale = try TestSocketClient.bindWithoutListening(at: fixture.socketURL)
        defer { Darwin.close(stale) }
        #expect(FileManager.default.fileExists(atPath: fixture.socketURL.path))

        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        try client.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(client.readReply() == .filters([]))
    }

    @Test func stopRemovesTheSocketFile() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()
        #expect(FileManager.default.fileExists(atPath: fixture.socketURL.path))

        fixture.server.stop()

        #expect(!FileManager.default.fileExists(atPath: fixture.socketURL.path))
    }

    @Test func twoClientsAreServedOneAfterTheOther() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()

        let first = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { first.close() }
        let second = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { second.close() }
        // The second client sends first, but the server is still waiting on the first client.
        try second.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(second.readReply(waitSeconds: 0.3) == nil)

        try first.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(first.readReply() == .filters([]))
        #expect(second.readReply() == .filters([]))
    }

    @Test func silentClientIsDroppedAfterTimeout() throws {
        let fixture = try Fixture(timeout: 0.3)
        defer { fixture.remove() }
        try fixture.server.start()

        let silent = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { silent.close() }
        // The server hangs up without a reply once the timeout has passed.
        let outcome = silent.readUntilClosed(waitSeconds: 5)
        #expect(outcome.data.isEmpty)
        #expect(outcome.sawClose)

        let next = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { next.close() }
        try next.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(next.readReply() == .filters([]))
    }

    @Test func oversizedRequestIsRejectedWithoutReply() throws {
        let fixture = try Fixture(timeout: 3)
        defer { fixture.remove() }
        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        // No newline: the server must stop reading at the limit instead of waiting for the
        // timeout, so the close has to arrive long before the 3 s timeout.
        let oversized = Data(
            repeating: UInt8(ascii: "a"), count: ScriptFraming.maximumMessageBytes + 1)
        client.sendIgnoringFailure(oversized)

        let outcome = client.readUntilClosed(waitSeconds: 1)
        #expect(outcome.data.isEmpty)
        #expect(outcome.sawClose)
    }

    @Test func oversizedRequestWithNewlineIsRejectedWithoutReply() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        var oversized = Data(repeating: UInt8(ascii: "a"), count: ScriptFraming.maximumMessageBytes)
        oversized.append(UInt8(ascii: "\n"))
        client.sendIgnoringFailure(oversized)

        let outcome = client.readUntilClosed(waitSeconds: 1)
        #expect(outcome.data.isEmpty)
        #expect(outcome.sawClose)
    }

    @Test func slowDripClientIsDroppedAtTheDeadline() throws {
        let fixture = try Fixture(timeout: 0.3)
        defer { fixture.remove() }
        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        // One byte every 0.1 s never lets a single wait run out, only the overall deadline does.
        let droppedAfter = client.dripUntilClosed(interval: 0.1, maximumSeconds: 3)

        let elapsed = try #require(droppedAfter)
        #expect(elapsed < PerformanceBudget.limit(1))
    }

    @Test(arguments: [false, true])
    func stalledReaderIsDroppedWhileTheReplyIsSent(trickle: Bool) throws {
        let fixture = try Fixture(timeout: 0.5)
        defer { fixture.remove() }
        let id = try fixture.store.record(text: String(repeating: "a", count: 900_000)).contentID
        try fixture.server.start()

        // A reply far larger than the socket buffers, read not at all or only a trickle.
        let stalled = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { stalled.close() }
        try stalled.send(try ScriptFraming.encode(ScriptRequest.get(id: id, filter: nil)))
        let next = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { next.close() }
        try next.send(try ScriptFraming.encode(ScriptRequest.filters))
        if trickle {
            stalled.startTrickleRead(seconds: 4)
        }

        let started = Date()
        let reply = next.readReply(waitSeconds: 3)

        #expect(reply == .filters([]))
        #expect(Date().timeIntervalSince(started) < PerformanceBudget.limit(2))
    }

    @Test func switchedOffServerAnswersInterfaceOffWithoutCallingTheHandler() throws {
        let fixture = try Fixture(isEnabled: { false })
        defer { fixture.remove() }
        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        try client.send(try ScriptFraming.encode(ScriptRequest.add(text: "must not be stored")))

        #expect(client.readReply() == .failure(.interfaceOff))
        let rows = try fixture.database.open().read { connection in
            try connection.query("SELECT text FROM contents") { $0.text(0) }
        }
        #expect(rows.isEmpty)
    }

    @Test func serverChecksTheSwitchForEveryRequest() throws {
        let enabled = LockedFlag(true)
        let fixture = try Fixture(isEnabled: { enabled.value })
        defer { fixture.remove() }
        try fixture.server.start()

        let first = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { first.close() }
        try first.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(first.readReply() == .filters([]))

        enabled.value = false
        let second = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { second.close() }
        try second.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(second.readReply() == .failure(.interfaceOff))
    }

    @Test func garbageRequestGetsInvalidArgument() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        try client.send(Data("not json at all\n".utf8))

        #expect(client.readReply() == .failure(.invalidArgument))
    }

    @Test func socketWorksForLongDirectoryPaths() throws {
        let fixture = try Fixture(
            nestedDirectories: Array(repeating: "long-directory-name", count: 6))
        defer { fixture.remove() }
        #expect(fixture.socketURL.path.utf8.count > 104)

        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        try client.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(client.readReply() == .filters([]))
        fixture.server.stop()
        #expect(!FileManager.default.fileExists(atPath: fixture.socketURL.path))
    }
}

/// A flag that tests flip while a server thread reads it.
final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Bool

    init(_ value: Bool) { current = value }

    var value: Bool {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
}

/// A plain `AF_UNIX` client, independent of the command-line tool.
final class TestSocketClient: @unchecked Sendable {
    struct Failure: Error {}

    private var descriptor: Int32
    private let readerStopped = LockedFlag(false)
    private let readerFinished = DispatchGroup()

    init(connectingTo url: URL) throws {
        descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure() }
        var noSignal: Int32 = 1
        setsockopt(
            descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        let status = ScriptSocketAddress.withAddress(for: url) { address, length in
            Darwin.connect(descriptor, address, length)
        }
        guard status == 0 else {
            Darwin.close(descriptor)
            throw Failure()
        }
    }

    /// Binds a socket file and leaves it behind without listening, like a crashed server would.
    static func bindWithoutListening(at url: URL) throws -> Int32 {
        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure() }
        let status = ScriptSocketAddress.withAddress(for: url) { address, length in
            Darwin.bind(descriptor, address, length)
        }
        guard status == 0 else {
            Darwin.close(descriptor)
            throw Failure()
        }
        return descriptor
    }

    func close() {
        // A background reader must be gone before the descriptor is closed and its number reused.
        readerStopped.value = true
        readerFinished.wait()
        guard descriptor >= 0 else { return }
        Darwin.close(descriptor)
        descriptor = -1
    }

    func send(_ data: Data) throws {
        guard writeAll(data) else { throw Failure() }
    }

    /// For oversized payloads the server may hang up before the whole payload is written.
    func sendIgnoringFailure(_ data: Data) {
        _ = writeAll(data)
    }

    private func writeAll(_ data: Data) -> Bool {
        var sent = 0
        let total = data.count
        return data.withUnsafeBytes { buffer -> Bool in
            while sent < total {
                let count = Darwin.send(
                    descriptor, buffer.baseAddress! + sent, total - sent, 0)
                if count <= 0 { return false }
                sent += count
            }
            return true
        }
    }

    /// Everything the server sends until it closes the connection. `sawClose` tells an end of
    /// stream from `waitSeconds` of silence.
    func readUntilClosed(waitSeconds: TimeInterval = 5) -> (data: Data, sawClose: Bool) {
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while pollReadable(waitSeconds) {
            let count = Darwin.recv(descriptor, &buffer, buffer.count, 0)
            if count <= 0 { return (received, true) }
            received.append(contentsOf: buffer[0..<count])
        }
        return (received, false)
    }

    /// Sends one byte every `interval` seconds and returns after how long the server hung up,
    /// or nil when it did not within `maximumSeconds`.
    func dripUntilClosed(interval: TimeInterval, maximumSeconds: TimeInterval) -> TimeInterval? {
        let started = Date()
        while Date().timeIntervalSince(started) < maximumSeconds {
            guard writeAll(Data("a".utf8)) else { return Date().timeIntervalSince(started) }
            Thread.sleep(forTimeInterval: interval)
        }
        return nil
    }

    /// Reads a little every 0.1 s in the background until `seconds` pass or `close()` is called.
    func startTrickleRead(seconds: TimeInterval) {
        readerFinished.enter()
        DispatchQueue.global().async { [self] in
            defer { readerFinished.leave() }
            trickleRead(seconds: seconds)
        }
    }

    private func trickleRead(seconds: TimeInterval) {
        let started = Date()
        var buffer = [UInt8](repeating: 0, count: 100)
        while Date().timeIntervalSince(started) < seconds, !readerStopped.value {
            let count = Darwin.recv(descriptor, &buffer, buffer.count, MSG_DONTWAIT)
            if count == 0 || (count < 0 && errno != EAGAIN) { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    /// The first reply line, or nil when nothing complete arrives within `waitSeconds`.
    func readReply(waitSeconds: TimeInterval = 5) -> ScriptReply? {
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while !received.contains(UInt8(ascii: "\n")), pollReadable(waitSeconds) {
            let count = Darwin.recv(descriptor, &buffer, buffer.count, 0)
            if count <= 0 { break }
            received.append(contentsOf: buffer[0..<count])
        }
        guard received.contains(UInt8(ascii: "\n")) else { return nil }
        return try? ScriptFraming.decode(ScriptReply.self, from: received)
    }

    private func pollReadable(_ seconds: TimeInterval) -> Bool {
        var entry = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        return poll(&entry, 1, Int32(seconds * 1000)) > 0
    }
}
