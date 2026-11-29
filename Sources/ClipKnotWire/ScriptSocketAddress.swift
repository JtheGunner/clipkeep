import Darwin
import Foundation

/// Builds `sockaddr_un` values for the script socket, including paths longer than `sun_path`.
public enum ScriptSocketAddress {
    /// `sockaddr_un.sun_path` holds 104 bytes on macOS, including the terminating NUL.
    private static let maximumAbsolutePathBytes = 103
    /// `chdir` changes the whole process, so the long-path technique runs one at a time.
    private static let workingDirectoryLock = NSLock()

    /// Runs `body` with a socket address for `url`. A path that fits `sun_path` is used as it is;
    /// a longer one is reached by opening its directory, switching into it and using only the file
    /// name, which is why this is serialized for the whole process. Returns -1 when no address
    /// can be built.
    public static func withAddress(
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
}
