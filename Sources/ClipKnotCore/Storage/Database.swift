import Foundation
import SQLCipher
import os

/// Which connection of a `Database` a lookup runs on.
public enum ReadConnection: Sendable {
    /// The connection that also writes. A lookup waits for its turn behind a running write.
    case writer
    /// A second, read-only connection for the lookups of typing. It does not wait for a running
    /// write and sees committed data only.
    case search
}

/// An encrypted SQLite database (SQLCipher). `read` and `write` are serialized on one queue over
/// one connection. `read(from: .search)` runs next to them, on a read-only connection with a
/// queue of its own (WAL).
/// Statements always use bound parameters; never build SQL from user input.
/// The API is not re-entrant: do not call `read` or `write` from inside their closures.
public final class Database: @unchecked Sendable {
    private enum SearchConnection {
        case unopened
        case open(Database)
        case unavailable
    }

    private static let queueKey = DispatchSpecificKey<Void>()
    private static let logger = Logger(subsystem: AppInfo.bundleIdentifier, category: "database")
    private let queue = DispatchQueue(label: "li.wuermli.clipknot.database")
    private let connection: Connection
    private let path: String
    private let key: Data
    private let searchConnectionLock = NSLock()
    /// Guarded by `searchConnectionLock`.
    private var searchConnection: SearchConnection

    /// Opens or creates the database at `path` and unlocks it with a 32-byte `key`. With
    /// `readOnly`, the file must exist and nothing is created, switched to WAL or written.
    public init(path: String, key: Data, readOnly: Bool = false) throws {
        precondition(key.count == 32, "The database key must be 32 bytes")
        var opened: OpaquePointer?
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        guard sqlite3_open_v2(path, &opened, flags, nil) == SQLITE_OK, let handle = opened else {
            let message = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "out of memory"
            sqlite3_close(opened)
            throw DatabaseError.open(message)
        }

        // All fallible setup happens before `self.connection` is assigned, so a failure closes
        // the handle exactly once and never runs `deinit`.
        let setup = Connection(handle: handle)
        do {
            sqlite3_busy_timeout(handle, 5_000)
            let hexKey = key.map { String(format: "%02x", $0) }.joined()
            try setup.execute("PRAGMA key = \"x'\(hexKey)'\"")
            let cipherVersion = try setup.query("PRAGMA cipher_version") { $0.text(0) }
            guard cipherVersion.first?.isEmpty == false else {
                throw DatabaseError.open("SQLCipher is not the linked SQLite library")
            }
            try Self.verifyKey(setup)
            if !readOnly {
                _ = try setup.query("PRAGMA journal_mode = WAL") { $0.text(0) }
                try setup.execute("PRAGMA foreign_keys = ON")
                // REPLACE conflicts delete rows implicitly; the index triggers must fire for those too.
                try setup.execute("PRAGMA recursive_triggers = ON")
            }
        } catch {
            sqlite3_close(handle)
            throw error
        }
        connection = setup
        self.path = path
        self.key = key
        searchConnection = readOnly ? .unavailable : .unopened
        queue.setSpecific(key: Self.queueKey, value: ())
    }

    deinit {
        // The search connection closes first: the writer, as the last one, can then checkpoint
        // and remove the WAL.
        searchConnection = .unavailable
        sqlite3_close(connection.handle)
    }

    public func read<T>(_ body: (Connection) throws -> T) throws -> T {
        try onQueue { try body(connection) }
    }

    /// A read on the chosen connection. On `.search`, all statements of `body` see one committed
    /// state and writing fails. When the search connection cannot be opened, this is `read`.
    public func read<T>(from source: ReadConnection, _ body: (Connection) throws -> T) throws -> T {
        guard source == .search, let searcher = openSearchConnection() else {
            return try read(body)
        }
        return try searcher.transaction("BEGIN", body)
    }

    /// Runs `body` in a transaction that rolls back when it throws.
    public func write<T>(_ body: (Connection) throws -> T) throws -> T {
        try transaction("BEGIN IMMEDIATE", body)
    }

    private func transaction<T>(_ begin: String, _ body: (Connection) throws -> T) throws -> T {
        try onQueue {
            try connection.execute(begin)
            do {
                let result = try body(connection)
                try connection.execute("COMMIT")
                return result
            } catch {
                try? connection.execute("ROLLBACK")
                throw error
            }
        }
    }

    /// Opens the search connection on first use, which is after the migrations, with the path and
    /// key of this database. A failure is final for this instance.
    private func openSearchConnection() -> Database? {
        searchConnectionLock.withLock {
            switch searchConnection {
            case .open(let searcher): return searcher
            case .unavailable: return nil
            case .unopened:
                do {
                    let searcher = try Database(path: path, key: key, readOnly: true)
                    searchConnection = .open(searcher)
                    return searcher
                } catch {
                    Self.logger.error(
                        "No search connection, searching waits for writes: \(String(describing: error), privacy: .public)"
                    )
                    searchConnection = .unavailable
                    return nil
                }
            }
        }
    }

    private func onQueue<T>(_ work: () throws -> T) throws -> T {
        precondition(
            DispatchQueue.getSpecific(key: Self.queueKey) == nil,
            "Database.read/write must not be nested")
        return try queue.sync(execute: work)
    }

    /// A wrong key makes the first read fail with SQLITE_NOTADB. Other failures (a lock, I/O)
    /// are passed through so callers never mistake them for a wrong key.
    private static func verifyKey(_ connection: Connection) throws {
        do {
            _ = try connection.query("SELECT count(*) FROM sqlite_master") { $0.int(0) }
        } catch DatabaseError.step(let code, _) where code == SQLITE_NOTADB {
            throw DatabaseError.wrongKey
        } catch DatabaseError.prepare(let code, _) where code == SQLITE_NOTADB {
            throw DatabaseError.wrongKey
        }
    }
}
