import Foundation

/// The rich flavours kept next to a text entry. The database is encrypted as a whole, so the
/// flavours are encrypted like the text. Rows go away with their entry.
public struct FlavourStore: Sendable {
    /// All flavours together may take this much; the oldest are removed first, never the text.
    public static let maximumTotalBytes = 200_000_000

    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    /// The stored flavours of an entry by pasteboard type; empty for none.
    public func flavours(contentID: Int64) throws -> [String: Data] {
        try database.read { connection in
            let rows = try connection.query(
                "SELECT type, data FROM content_flavors WHERE content_id = ?", [.int(contentID)]
            ) { ($0.text(0), $0.blob(1)) }
            return Dictionary(rows, uniquingKeysWith: { first, _ in first })
        }
    }

    /// The pasteboard types of the stored flavours, sorted; the blobs are not read.
    public func types(contentID: Int64) throws -> [String] {
        try database.read { try Self.types(contentID: contentID, in: $0) }
    }

    static func types(contentID: Int64, in connection: Connection) throws -> [String] {
        try connection.query(
            "SELECT type FROM content_flavors WHERE content_id = ? ORDER BY type",
            [.int(contentID)]
        ) { $0.text(0) }
    }

    public func totalBytes() throws -> Int {
        try database.read { connection in
            try connection.query("SELECT coalesce(sum(length(data)), 0) FROM content_flavors") {
                Int($0.int(0))
            }.first ?? 0
        }
    }

    /// Replaces the flavours of an entry with `flavours`; none clears them. Entries that are
    /// images or secrets never hold flavours. Runs in the transaction of the caller.
    public static func replace(
        contentID: Int64, with flavours: [String: Data], in connection: Connection
    ) throws {
        let allowed =
            try connection.query(
                "SELECT 1 FROM contents WHERE id = ? AND kind NOT IN ('image', 'secret')",
                [.int(contentID)]
            ) { _ in 1 }.isEmpty == false
        try connection.execute(
            "DELETE FROM content_flavors WHERE content_id = ?", [.int(contentID)])
        guard allowed else { return }
        for (type, data) in flavours where RichFlavour.supportedTypes.contains(type) {
            try connection.execute(
                "INSERT INTO content_flavors (content_id, type, data) VALUES (?, ?, ?)",
                [.int(contentID), .text(type), .blob(data)])
        }
        try prune(maximumBytes: maximumTotalBytes, in: connection)
    }

    /// Removes the flavours of the least recently copied entries until the rest fits.
    public static func prune(maximumBytes: Int, in connection: Connection) throws {
        var total =
            try connection.query("SELECT coalesce(sum(length(data)), 0) FROM content_flavors") {
                Int($0.int(0))
            }.first ?? 0
        guard total > maximumBytes else { return }
        let rows = try connection.query(
            """
            SELECT f.content_id, f.type, length(f.data) FROM content_flavors f
            JOIN contents c ON c.id = f.content_id
            ORDER BY c.last_copied_at ASC, f.content_id ASC
            """
        ) { ($0.int(0), $0.text(1), Int($0.int(2))) }
        for (contentID, type, size) in rows where total > maximumBytes {
            try connection.execute(
                "DELETE FROM content_flavors WHERE content_id = ? AND type = ?",
                [.int(contentID), .text(type)])
            total -= size
        }
    }
}
