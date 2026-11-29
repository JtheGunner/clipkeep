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

        /// Uses a short directory under `/tmp` so the normal tests stay below the socket path limit.
        init(timeout: TimeInterval = 5, nestedDirectories: [String] = []) throws {
            database = try TemporaryDatabase()
            let root = URL(fileURLWithPath: "/tmp/ck-\(UUID().uuidString.prefix(8))")
            directory = nestedDirectories.reduce(root) {
                $0.appendingPathComponent($1, isDirectory: true)
            }
            socketURL = directory.appendingPathComponent("run", isDirectory: true)
                .appendingPathComponent("s.sock")
            let opened = try database.open()
            let store = ContentStore(database: opened)
            let handler = ScriptCommandHandler(
                database: opened, search: SearchService(database: opened),
                filters: { [CustomFilter]() }, pipeline: CapturePipeline(store: store),
                clipboard: RecordingScriptClipboard())
            server = ScriptSocketServer(
                socketURL: socketURL, handler: handler, requestTimeoutSeconds: timeout)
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
        #expect(client.readAll().isEmpty)
    }

    @Test func socketAndDirectoryHavePrivateModes() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()

        #expect(try mode(fixture.socketURL) == 0o600)
        #expect(try mode(fixture.socketURL.deletingLastPathComponent()) == 0o700)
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
        #expect(silent.readAll(waitSeconds: 5).isEmpty)

        let next = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { next.close() }
        try next.send(try ScriptFraming.encode(ScriptRequest.filters))
        #expect(next.readReply() == .filters([]))
    }

    @Test func oversizedRequestIsRejectedWithoutReply() throws {
        let fixture = try Fixture()
        defer { fixture.remove() }
        try fixture.server.start()

        let client = try TestSocketClient(connectingTo: fixture.socketURL)
        defer { client.close() }
        // No newline: the server must stop reading at the limit instead of buffering forever.
        let oversized = Data(
            repeating: UInt8(ascii: "a"), count: ScriptFraming.maximumMessageBytes + 1)
        client.sendIgnoringFailure(oversized)

        #expect(client.readAll(waitSeconds: 5).isEmpty)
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

        #expect(client.readAll(waitSeconds: 5).isEmpty)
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

/// A plain `AF_UNIX` client, independent of the command-line tool.
private final class TestSocketClient {
    struct Failure: Error {}

    private var descriptor: Int32

    init(connectingTo url: URL) throws {
        descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw Failure() }
        let status = ScriptSocketServer.withSocketAddress(for: url) { address, length in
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
        let status = ScriptSocketServer.withSocketAddress(for: url) { address, length in
            Darwin.bind(descriptor, address, length)
        }
        guard status == 0 else {
            Darwin.close(descriptor)
            throw Failure()
        }
        return descriptor
    }

    func close() {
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

    /// Everything the server sends until it closes the connection; stops waiting after
    /// `waitSeconds` of silence.
    func readAll(waitSeconds: TimeInterval = 5) -> Data {
        var received = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while pollReadable(waitSeconds) {
            let count = Darwin.recv(descriptor, &buffer, buffer.count, 0)
            if count <= 0 { break }
            received.append(contentsOf: buffer[0..<count])
        }
        return received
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
