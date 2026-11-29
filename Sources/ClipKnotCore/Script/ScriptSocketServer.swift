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
        /// Something that is not a socket sits at the socket path; it is left untouched.
        case pathOccupied
        /// Another instance answers on the socket path; it is left running.
        case alreadyRunning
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
    private var boundIdentity: FileIdentity?

    /// Which file a path pointed to when the socket was bound.
    private struct FileIdentity: Equatable {
        let device: dev_t
        let inode: ino_t

        init?(path: String) {
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            device = info.st_dev
            inode = info.st_ino
        }
    }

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
            try removeStaleSocketFile()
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
        // Only the file this instance bound; the path may belong to someone else by now.
        let identity = stateLock.withLock {
            defer { boundIdentity = nil }
            return boundIdentity
        }
        if let identity, FileIdentity(path: socketURL.path) == identity {
            unlink(socketURL.path)
        }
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

    /// A socket file left by a crashed run would make `bind` fail, so it is replaced. A file of
    /// another type, or a socket somebody still listens on, is never removed.
    private func removeStaleSocketFile() throws {
        var info = stat()
        guard lstat(socketURL.path, &info) == 0 else { return }
        guard (info.st_mode & S_IFMT) == S_IFSOCK else { throw StartError.pathOccupied }
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        guard probe >= 0 else { throw StartError.socketUnavailable }
        defer { Darwin.close(probe) }
        let connected = Self.withSocketAddress(for: socketURL) { address, length in
            Darwin.connect(probe, address, length)
        }
        guard connected != 0 else { throw StartError.alreadyRunning }
        unlink(socketURL.path)
    }

    private func openListeningSocket() throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw StartError.socketUnavailable }
        var failure: StartError?
        let bound = Self.withSocketAddress(for: socketURL) { address, length in
            Darwin.bind(descriptor, address, length)
        }
        if bound != 0 {
            Darwin.close(descriptor)
            throw StartError.bindFailed
        }
        boundIdentity = FileIdentity(path: socketURL.path)
        if chmod(socketURL.path, 0o600) != 0 {
            failure = .bindFailed
        } else if listen(descriptor, 16) != 0 {
            failure = .listenFailed
        } else if fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK) != 0 {
            failure = .socketUnavailable
        }
        if let failure {
            Darwin.close(descriptor)
            unlink(socketURL.path)
            boundIdentity = nil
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
        // Every wait is bounded by `poll` against one deadline, so the connection never blocks.
        _ = fcntl(connection, F_SETFL, fcntl(connection, F_GETFL) | O_NONBLOCK)
        var noSignal: Int32 = 1
        setsockopt(
            connection, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        let deadline = Deadline(seconds: requestTimeoutSeconds)

        guard case .line(let line) = readRequestLine(from: connection, until: deadline) else {
            return
        }
        let reply: ScriptReply
        if let request = try? ScriptFraming.decode(ScriptRequest.self, from: line) {
            reply = handler.handle(request)
        } else {
            reply = .failure(.invalidArgument)
        }
        // An unencodable reply cannot be sent; the client sees the connection close instead.
        guard let data = try? ScriptFraming.encode(reply) else { return }
        Self.writeAll(data, to: connection, until: deadline)
    }

    /// One monotonic point in time for a whole request, reading and replying together.
    private struct Deadline {
        private let end: UInt64

        init(seconds: TimeInterval) {
            end = DispatchTime.now().uptimeNanoseconds + UInt64(max(0, seconds) * 1_000_000_000)
        }

        var remainingMilliseconds: Int32 {
            let now = DispatchTime.now().uptimeNanoseconds
            guard end > now else { return 0 }
            return Int32(clamping: (end - now + 999_999) / 1_000_000)
        }
    }

    /// Waits until the descriptor is ready or the deadline passes; false means the deadline.
    private static func wait(for events: Int16, on descriptor: Int32, until deadline: Deadline)
        -> Bool
    {
        while true {
            let remaining = deadline.remainingMilliseconds
            guard remaining > 0 else { return false }
            var entry = pollfd(fd: descriptor, events: events, revents: 0)
            let result = poll(&entry, 1, remaining)
            if result > 0 { return true }
            if result == 0 { return false }
            if errno != EINTR { return false }
        }
    }

    private enum ReadOutcome {
        case line(Data)
        case dropped
    }

    /// Reads up to the first newline. Gives up, without a reply, when the message passes the size
    /// limit, when the deadline passes, or when the client leaves early.
    private func readRequestLine(from descriptor: Int32, until deadline: Deadline) -> ReadOutcome {
        var received = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while Self.wait(for: Int16(POLLIN), on: descriptor, until: deadline) {
            let count = recv(descriptor, &chunk, chunk.count, 0)
            if count < 0, errno == EAGAIN || errno == EINTR { continue }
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

    /// Sends everything or gives up when the deadline passes, so a reader that stalls cannot hold
    /// the serving slot.
    private static func writeAll(_ data: Data, to descriptor: Int32, until deadline: Deadline) {
        data.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                guard wait(for: Int16(POLLOUT), on: descriptor, until: deadline) else { return }
                let count = send(descriptor, buffer.baseAddress! + sent, buffer.count - sent, 0)
                if count < 0, errno == EAGAIN || errno == EINTR { continue }
                guard count > 0 else { return }
                sent += count
            }
        }
    }
}
