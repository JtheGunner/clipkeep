import ClipKnotWire
import Darwin
import Foundation

/// Serves the scriptable interface on a Unix domain socket: one JSON request line, one JSON reply
/// line, then the connection is closed. Requests are handled one at a time. Replies and failures
/// never carry request content or error descriptions.
public final class ScriptSocketServer: @unchecked Sendable {
    /// Why `start()` failed. Only the failing step is named, never a path or a system message.
    public enum StartError: Error, Equatable {
        case directoryUnavailable
        case socketUnavailable
        case bindFailed
        case listenFailed
    }

    /// `sockaddr_un.sun_path` holds 104 bytes on macOS, including the terminating NUL.
    private static let maximumAbsolutePathBytes = 103
    /// `chdir` changes the whole process, so the long-path technique runs one at a time.
    private static let workingDirectoryLock = NSLock()

    private let socketURL: URL
    private let handler: ScriptCommandHandler
    private let requestTimeoutSeconds: TimeInterval
    private let queue = DispatchQueue(label: "clipknot.script-socket-server")
    private let stateLock = NSLock()
    private var listener: DispatchSourceRead?

    public init(
        socketURL: URL, handler: ScriptCommandHandler,
        requestTimeoutSeconds: TimeInterval = TimeInterval(ScriptLimits.requestTimeoutSeconds)
    ) {
        self.socketURL = socketURL
        self.handler = handler
        self.requestTimeoutSeconds = requestTimeoutSeconds
    }

    /// Creates the private directory, replaces a stale socket file and starts listening.
    /// Does nothing when the server already runs.
    public func start() throws {
        try stateLock.withLock {
            guard listener == nil else { return }
            try prepareDirectory()
            // A socket file left by a crashed run would make `bind` fail.
            unlink(socketURL.path)
            let descriptor = try openListeningSocket()
            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setEventHandler { [weak self] in self?.acceptPendingConnection(on: descriptor) }
            source.setCancelHandler { Darwin.close(descriptor) }
            listener = source
            source.resume()
        }
    }

    /// Stops listening and removes the socket file. A request in progress finishes first.
    public func stop() {
        let source = stateLock.withLock {
            defer { listener = nil }
            return listener
        }
        guard let source else { return }
        source.cancel()
        // Waits for a request in progress, and for the cancel handler to close the descriptor.
        queue.sync {}
        unlink(socketURL.path)
    }

    // MARK: - Setup

    private func prepareDirectory() throws {
        let directory = socketURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        } catch {
            throw StartError.directoryUnavailable
        }
        // An existing directory keeps its mode on creation, so set it explicitly.
        guard chmod(directory.path, 0o700) == 0 else { throw StartError.directoryUnavailable }
    }

    private func openListeningSocket() throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw StartError.socketUnavailable }
        var failure: StartError?
        let bound = Self.withSocketAddress(for: socketURL) { address, length in
            Darwin.bind(descriptor, address, length)
        }
        if bound != 0 {
            failure = .bindFailed
        } else if chmod(socketURL.path, 0o600) != 0 {
            failure = .bindFailed
        } else if listen(descriptor, 16) != 0 {
            failure = .listenFailed
        } else if fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK) != 0 {
            failure = .socketUnavailable
        }
        if let failure {
            Darwin.close(descriptor)
            unlink(socketURL.path)
            throw failure
        }
        return descriptor
    }

    /// Runs `body` with a socket address for `url`. A path that fits `sun_path` is used as it is;
    /// a longer one is reached by opening its directory, switching into it and using only the file
    /// name, which is why this is serialized for the whole process. Returns -1 when no address
    /// can be built.
    static func withSocketAddress(
        for url: URL, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32
    ) -> Int32 {
        if url.path.utf8.count <= maximumAbsolutePathBytes {
            return withAddress(path: url.path, body)
        }
        return workingDirectoryLock.withLock {
            let previous = open(".", O_RDONLY)
            let directory = open(url.deletingLastPathComponent().path, O_RDONLY)
            defer {
                if previous >= 0 { Darwin.close(previous) }
                if directory >= 0 { Darwin.close(directory) }
            }
            guard previous >= 0, directory >= 0, fchdir(directory) == 0 else { return -1 }
            defer { _ = fchdir(previous) }
            return withAddress(path: url.lastPathComponent, body)
        }
    }

    private static func withAddress(
        path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32
    ) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < capacity else { return -1 }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    // MARK: - Serving

    private func acceptPendingConnection(on listenDescriptor: Int32) {
        let connection = accept(listenDescriptor, nil, nil)
        guard connection >= 0 else { return }
        defer { Darwin.close(connection) }
        // The listening socket is non-blocking; the connection must block up to the timeout.
        _ = fcntl(connection, F_SETFL, fcntl(connection, F_GETFL) & ~O_NONBLOCK)
        var noSignal: Int32 = 1
        setsockopt(
            connection, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        applyTimeout(to: connection)

        switch readRequestLine(from: connection) {
        case .dropped:
            return
        case .line(let line):
            let reply: ScriptReply
            if let request = try? ScriptFraming.decode(ScriptRequest.self, from: line) {
                reply = handler.handle(request)
            } else {
                reply = .failure(.invalidArgument)
            }
            // An unencodable reply cannot be sent; the client sees the connection close instead.
            guard let data = try? ScriptFraming.encode(reply) else { return }
            writeAll(data, to: connection)
        }
    }

    private func applyTimeout(to descriptor: Int32) {
        let whole = requestTimeoutSeconds.rounded(.down)
        var timeout = timeval(
            tv_sec: Int(whole), tv_usec: Int32((requestTimeoutSeconds - whole) * 1_000_000))
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, size)
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, size)
    }

    private enum ReadOutcome {
        case line(Data)
        case dropped
    }

    /// Reads up to the first newline. Gives up, without a reply, when the message passes the size
    /// limit, when the whole read takes longer than the timeout, or when the client leaves early.
    private func readRequestLine(from descriptor: Int32) -> ReadOutcome {
        let deadline = Date().addingTimeInterval(requestTimeoutSeconds)
        var received = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while Date() < deadline {
            let count = recv(descriptor, &chunk, chunk.count, 0)
            guard count > 0 else { return .dropped }
            let searchStart = received.count
            received.append(contentsOf: chunk[0..<count])
            if let newline = received[searchStart...].firstIndex(of: UInt8(ascii: "\n")) {
                // The limit counts the whole message including its newline.
                guard newline + 1 <= ScriptFraming.maximumMessageBytes else { return .dropped }
                return .line(received.prefix(newline + 1))
            }
            guard received.count < ScriptFraming.maximumMessageBytes else { return .dropped }
        }
        return .dropped
    }

    private func writeAll(_ data: Data, to descriptor: Int32) {
        data.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                let count = send(descriptor, buffer.baseAddress! + sent, buffer.count - sent, 0)
                guard count > 0 else { return }
                sent += count
            }
        }
    }
}
