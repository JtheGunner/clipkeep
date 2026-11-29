import ClipKnotWire
import Darwin
import Foundation

public enum ClientError: Error, Equatable, Sendable {
    /// No socket, nobody listening, or the server dropped the connection without a reply.
    case unavailable
    /// The server did not answer within the request timeout.
    case timedOut
    /// The request does not fit the message size limit.
    case requestTooLarge
    /// The server's reply could not be read.
    case invalidReply
}

/// Sends one request to the running app and waits for its one reply. Connecting, sending and
/// reading share a single deadline, so a hung server cannot hold a script for longer than that.
public struct SocketClient: Sendable {
    private let socketURL: URL
    private let timeoutSeconds: TimeInterval

    /// `timeoutSeconds` is capped at `ScriptLimits.requestTimeoutSeconds`.
    public init(
        socketURL: URL,
        timeoutSeconds: TimeInterval = TimeInterval(ScriptLimits.requestTimeoutSeconds)
    ) {
        self.socketURL = socketURL
        self.timeoutSeconds = min(timeoutSeconds, TimeInterval(ScriptLimits.requestTimeoutSeconds))
    }

    public func send(_ request: ScriptRequest) throws -> ScriptReply {
        let message: Data
        do {
            message = try ScriptFraming.encode(request)
        } catch {
            throw ClientError.requestTooLarge
        }
        let deadline = Deadline(seconds: timeoutSeconds)
        let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw ClientError.unavailable }
        defer { Darwin.close(descriptor) }
        var noSignal: Int32 = 1
        setsockopt(
            descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
        guard fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK) == 0 else {
            throw ClientError.unavailable
        }

        try connect(descriptor, until: deadline)
        try writeAll(message, to: descriptor, until: deadline)
        let line = try readLine(from: descriptor, until: deadline)
        do {
            return try ScriptFraming.decode(ScriptReply.self, from: line)
        } catch {
            throw ClientError.invalidReply
        }
    }

    // MARK: - Steps

    private func connect(_ descriptor: Int32, until deadline: Deadline) throws {
        while true {
            // `errno` is read inside the closure: the address helper closes descriptors afterwards.
            var connectError: Int32 = 0
            let status = ScriptSocketAddress.withAddress(for: socketURL) { address, length in
                let result = Darwin.connect(descriptor, address, length)
                connectError = result == 0 ? 0 : errno
                return result
            }
            if status == 0 { return }
            switch connectError {
            case EINPROGRESS:
                guard Self.wait(for: Int16(POLLOUT), on: descriptor, until: deadline) else {
                    throw ClientError.timedOut
                }
                var pending: Int32 = 0
                var size = socklen_t(MemoryLayout<Int32>.size)
                getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &pending, &size)
                guard pending == 0 else { throw ClientError.unavailable }
                return
            case EAGAIN, EINTR:
                // A full backlog: try again shortly, within the deadline.
                guard deadline.remainingMilliseconds > 0 else { throw ClientError.timedOut }
                usleep(10_000)
            default:
                throw ClientError.unavailable
            }
        }
    }

    private func writeAll(_ data: Data, to descriptor: Int32, until deadline: Deadline) throws {
        try data.withUnsafeBytes { buffer in
            var sent = 0
            while sent < buffer.count {
                guard Self.wait(for: Int16(POLLOUT), on: descriptor, until: deadline) else {
                    throw ClientError.timedOut
                }
                let count = Darwin.send(
                    descriptor, buffer.baseAddress! + sent, buffer.count - sent, 0)
                if count < 0, errno == EAGAIN || errno == EINTR { continue }
                // The server went away while the request was being sent.
                guard count > 0 else { throw ClientError.unavailable }
                sent += count
            }
        }
    }

    private func readLine(from descriptor: Int32, until deadline: Deadline) throws -> Data {
        var received = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            guard Self.wait(for: Int16(POLLIN), on: descriptor, until: deadline) else {
                throw ClientError.timedOut
            }
            let count = Darwin.recv(descriptor, &chunk, chunk.count, 0)
            if count < 0, errno == EAGAIN || errno == EINTR { continue }
            guard count > 0 else {
                // Closed before a full reply: the server dropped the request.
                throw received.isEmpty ? ClientError.unavailable : ClientError.invalidReply
            }
            let searchStart = received.count
            received.append(contentsOf: chunk[0..<count])
            if let newline = received[searchStart...].firstIndex(of: UInt8(ascii: "\n")) {
                // The limit counts the whole line including its newline, however it arrived.
                guard newline + 1 <= ScriptFraming.maximumMessageBytes else {
                    throw ClientError.invalidReply
                }
                return received.prefix(newline + 1)
            }
            // No newline yet: the line is already at the limit, so its newline would exceed it.
            guard received.count < ScriptFraming.maximumMessageBytes else {
                throw ClientError.invalidReply
            }
        }
    }

    // MARK: - Deadline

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
}
