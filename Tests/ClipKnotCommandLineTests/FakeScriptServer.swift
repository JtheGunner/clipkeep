import ClipKnotWire
import Darwin
import Foundation

/// A minimal `AF_UNIX` server that answers each connection the way the test asks for.
final class FakeScriptServer: @unchecked Sendable {
    enum Behaviour {
        /// Reads one request line, then writes these bytes and closes.
        case reply(Data)
        /// Reads the request and then neither answers nor closes, until the server stops.
        case hang
        /// Accepts and closes at once, without a reply.
        case closeWithoutReply
    }

    struct Failure: Error {}

    let directory: URL
    let socketURL: URL
    private let behaviour: Behaviour
    private let listener: Int32
    private let lock = NSLock()
    private var requestLine = Data()
    private let finished = DispatchSemaphore(value: 0)
    private var stopped = false

    /// Uses a short directory under `/tmp` so the path stays below the socket path limit.
    init(_ behaviour: Behaviour, connections: Int = 1) throws {
        self.behaviour = behaviour
        directory = URL(fileURLWithPath: "/tmp/ckcli-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        socketURL = directory.appendingPathComponent("s.sock")
        listener = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard listener >= 0 else { throw Failure() }
        let bound = ScriptSocketAddress.withAddress(for: socketURL) { address, length in
            Darwin.bind(listener, address, length)
        }
        // Non-blocking, so `stop()` never waits for a client that does not come.
        guard bound == 0, Darwin.listen(listener, 4) == 0,
            fcntl(listener, F_SETFL, fcntl(listener, F_GETFL) | O_NONBLOCK) == 0
        else {
            Darwin.close(listener)
            throw Failure()
        }
        Thread.detachNewThread { [self] in
            for _ in 0..<connections { serveOneConnection() }
            finished.signal()
        }
    }

    /// The request the client sent, once the server has read it.
    var receivedRequest: Data {
        lock.withLock { requestLine }
    }

    func stop() {
        lock.withLock { stopped = true }
        _ = finished.wait(timeout: .now() + 5)
        Darwin.close(listener)
        try? FileManager.default.removeItem(at: directory)
    }

    private func serveOneConnection() {
        var connection = Darwin.accept(listener, nil, nil)
        while connection < 0 {
            guard !lock.withLock({ stopped }) else { return }
            usleep(5_000)
            connection = Darwin.accept(listener, nil, nil)
        }
        defer { Darwin.close(connection) }
        _ = fcntl(connection, F_SETFL, fcntl(connection, F_GETFL) & ~O_NONBLOCK)
        if case .closeWithoutReply = behaviour { return }
        readRequestLine(from: connection)
        switch behaviour {
        case .reply(let data):
            data.withUnsafeBytes { buffer in
                var sent = 0
                while sent < buffer.count {
                    let count = Darwin.send(
                        connection, buffer.baseAddress! + sent, buffer.count - sent, 0)
                    if count <= 0 { return }
                    sent += count
                }
            }
        case .hang:
            while !lock.withLock({ stopped }) { usleep(20_000) }
        case .closeWithoutReply:
            break
        }
    }

    private func readRequestLine(from connection: Int32) {
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = Darwin.recv(connection, &chunk, chunk.count, 0)
            guard count > 0 else { return }
            let done = lock.withLock {
                requestLine.append(contentsOf: chunk[0..<count])
                return requestLine.last == UInt8(ascii: "\n")
            }
            if done { return }
        }
    }
}
