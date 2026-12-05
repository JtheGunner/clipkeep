import Foundation

public struct NamedPasteboard: Sendable, Equatable, Identifiable {
    public let id: Int64
    public let name: String
    public let createdAt: Date
    /// Entries that are not deleted.
    public let entryCount: Int
}

/// One clipboard history entry in a pasteboard.
public struct PasteboardEntry: Sendable, Equatable, Identifiable {
    public let pasteboardID: Int64
    public let contentID: Int64
    public let text: String
    public let kind: String
    public let shortcut: String?
    public let addedAt: Date

    public var id: Int64 { contentID }
}

public enum PasteboardError: Error, Equatable {
    case emptyName
    case nameTaken(String)
    case notFound
    /// A shortcut is one word of letters, digits, `-` or `_`, at most `maximumShortcutLength` long.
    case invalidShortcut
    /// Another entry already has the shortcut, in the named pasteboard.
    case shortcutTaken(shortcut: String, pasteboardName: String)
    /// The entry is not in the pasteboard, so it cannot get a shortcut there.
    case entryNotInPasteboard
}

/// Pasteboards: named groups of clipboard history entries with an optional shortcut per entry. Entries in a
/// pasteboard are never removed by retention or by purging deleted items; only the user removes
/// them. Deleting a pasteboard removes the grouping, not the entries.
public struct PasteboardStore: Sendable {
    public static let maximumShortcutLength = 32
    public static let maximumNameLength = 80

    private let database: Database
    private let reads: ReadConnection

    /// `reads` is where `list` and `entry(forShortcut:)`, the lookups of a search, run.
    public init(database: Database, reads: ReadConnection = .writer) {
        self.database = database
        self.reads = reads
    }

    // MARK: - Pasteboards

    @discardableResult
    public func create(name: String, now: Date = Date()) throws -> NamedPasteboard {
        let name = try Self.cleaned(name)
        return try database.write { connection in
            try Self.requireFreeName(name, excluding: nil, in: connection)
            try connection.execute(
                "INSERT INTO pasteboards (name, name_key, created_at) VALUES (?, ?, ?)",
                [.text(name), .text(SearchText.fold(name)), SQLValue(now)])
            return NamedPasteboard(
                id: connection.lastInsertRowID, name: name, createdAt: now, entryCount: 0)
        }
    }

    public func rename(id: Int64, to name: String) throws {
        let name = try Self.cleaned(name)
        try database.write { connection in
            try Self.requireExists(id, in: connection)
            try Self.requireFreeName(name, excluding: id, in: connection)
            try connection.execute(
                "UPDATE pasteboards SET name = ?, name_key = ? WHERE id = ?",
                [.text(name), .text(SearchText.fold(name)), .int(id)])
        }
    }

    /// Removes the pasteboard with its memberships and shortcuts; the entries stay in the clipboard history.
    public func delete(id: Int64) throws {
        try database.write { connection in
            try Self.requireExists(id, in: connection)
            try connection.execute("DELETE FROM pasteboards WHERE id = ?", [.int(id)])
        }
    }

    /// Alphabetical by name.
    public func list() throws -> [NamedPasteboard] {
        try database.read(from: reads) { connection in
            try connection.query(
                """
                SELECT p.id, p.name, p.created_at,
                    (SELECT count(*) FROM pasteboard_items i
                        JOIN contents c ON c.id = i.content_id
                        WHERE i.pasteboard_id = p.id AND c.deleted_at IS NULL)
                FROM pasteboards p ORDER BY p.name_key, p.id
                """
            ) {
                NamedPasteboard(
                    id: $0.int(0), name: $0.text(1),
                    createdAt: Date(timeIntervalSince1970: $0.double(2)),
                    entryCount: Int($0.int(3)))
            }
        }
    }

    // MARK: - Entries

    /// Adds an entry; adding it again changes nothing.
    public func add(contentID: Int64, to pasteboardID: Int64, now: Date = Date()) throws {
        try database.write { connection in
            try Self.requireExists(pasteboardID, in: connection)
            let known = try connection.query(
                "SELECT 1 FROM contents WHERE id = ?", [.int(contentID)]
            ) { $0.int(0) }
            guard !known.isEmpty else { throw PasteboardError.notFound }
            try connection.execute(
                """
                INSERT OR IGNORE INTO pasteboard_items (pasteboard_id, content_id, added_at)
                VALUES (?, ?, ?)
                """,
                [.int(pasteboardID), .int(contentID), SQLValue(now)])
        }
    }

    /// Removes an entry and its shortcut from the pasteboard; the entry stays in the clipboard history.
    public func remove(contentID: Int64, from pasteboardID: Int64) throws {
        try database.write { connection in
            try connection.execute(
                "DELETE FROM pasteboard_items WHERE pasteboard_id = ? AND content_id = ?",
                [.int(pasteboardID), .int(contentID)])
        }
    }

    /// Entries that are not deleted, newest addition first.
    public func entries(in pasteboardID: Int64) throws -> [PasteboardEntry] {
        try database.read { connection in
            try connection.query(
                Self.entrySelect + """
                    WHERE i.pasteboard_id = ? AND c.deleted_at IS NULL
                    ORDER BY i.added_at DESC, i.content_id DESC
                    """,
                [.int(pasteboardID)], map: Self.entry)
        }
    }

    /// The pasteboards an entry is in, alphabetical.
    public func pasteboardIDs(containing contentID: Int64) throws -> [Int64] {
        try database.read { connection in
            try connection.query(
                """
                SELECT p.id FROM pasteboard_items i JOIN pasteboards p ON p.id = i.pasteboard_id
                WHERE i.content_id = ? ORDER BY p.name_key, p.id
                """,
                [.int(contentID)]
            ) { $0.int(0) }
        }
    }

    // MARK: - Shortcuts

    /// Gives the entry a shortcut (case-insensitive, stored in lower case) or clears it with
    /// `nil`. A shortcut another entry already uses is refused with `shortcutTaken`.
    public func setShortcut(_ shortcut: String?, contentID: Int64, in pasteboardID: Int64) throws {
        let normalized = try shortcut.map(Self.normalizedShortcut)
        try database.write { connection in
            let member = try connection.query(
                "SELECT 1 FROM pasteboard_items WHERE pasteboard_id = ? AND content_id = ?",
                [.int(pasteboardID), .int(contentID)]
            ) { $0.int(0) }
            guard !member.isEmpty else { throw PasteboardError.entryNotInPasteboard }
            if let normalized {
                let holder = try connection.query(
                    """
                    SELECT i.pasteboard_id, i.content_id, p.name FROM pasteboard_items i
                    JOIN pasteboards p ON p.id = i.pasteboard_id WHERE i.shortcut = ?
                    """,
                    [.text(normalized)]
                ) { (pasteboard: $0.int(0), content: $0.int(1), name: $0.text(2)) }.first
                if let holder, holder.pasteboard != pasteboardID || holder.content != contentID {
                    throw PasteboardError.shortcutTaken(
                        shortcut: normalized, pasteboardName: holder.name)
                }
            }
            try connection.execute(
                "UPDATE pasteboard_items SET shortcut = ? WHERE pasteboard_id = ? AND content_id = ?",
                [SQLValue(normalized), .int(pasteboardID), .int(contentID)])
        }
    }

    /// The entry a shortcut names, unless it is deleted.
    public func entry(forShortcut shortcut: String) throws -> PasteboardEntry? {
        let key = SearchText.fold(shortcut.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !key.isEmpty else { return nil }
        return try database.read(from: reads) { connection in
            try connection.query(
                Self.entrySelect + "WHERE i.shortcut = ? AND c.deleted_at IS NULL",
                [.text(key)], map: Self.entry
            ).first
        }
    }

    /// The pasteboard that `query` names with a leading `@`, and the rest of the query:
    /// "@Work docker" selects "Work" and leaves "docker". The longest matching name wins, and the
    /// name must end at a space or at the end of the query.
    public func pasteboardPrefix(in query: String) throws -> (
        pasteboard: NamedPasteboard, rest: String
    )? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("@") else { return nil }
        let typed = SearchText.fold(String(trimmed.dropFirst()))
        let matches = try list().filter { board in
            let key = SearchText.fold(board.name)
            return typed == key || typed.hasPrefix(key + " ")
        }
        guard let board = matches.max(by: { $0.name.count < $1.name.count }) else { return nil }
        let rest = String(typed.dropFirst(SearchText.fold(board.name).count))
        return (board, rest.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - Helpers

    private static let entrySelect = """
        SELECT i.pasteboard_id, i.content_id, c.text, c.kind, i.shortcut, i.added_at
        FROM pasteboard_items i JOIN contents c ON c.id = i.content_id\n
        """

    private static func entry(_ row: Row) -> PasteboardEntry {
        PasteboardEntry(
            pasteboardID: row.int(0), contentID: row.int(1), text: row.text(2), kind: row.text(3),
            shortcut: row.optionalText(4), addedAt: Date(timeIntervalSince1970: row.double(5)))
    }

    static func cleaned(_ name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw PasteboardError.emptyName }
        return String(name.prefix(maximumNameLength))
    }

    private static func normalizedShortcut(_ shortcut: String) throws -> String {
        let key = SearchText.fold(shortcut.trimmingCharacters(in: .whitespacesAndNewlines))
        let allowed = key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        guard !key.isEmpty, key.count <= maximumShortcutLength, allowed else {
            throw PasteboardError.invalidShortcut
        }
        return key
    }

    private static func requireExists(_ id: Int64, in connection: Connection) throws {
        let rows = try connection.query("SELECT 1 FROM pasteboards WHERE id = ?", [.int(id)]) {
            $0.int(0)
        }
        guard !rows.isEmpty else { throw PasteboardError.notFound }
    }

    private static func requireFreeName(
        _ name: String, excluding id: Int64?, in connection: Connection
    ) throws {
        let taken = try connection.query(
            "SELECT 1 FROM pasteboards WHERE name_key = ? AND id != ?",
            [.text(SearchText.fold(name)), .int(id ?? -1)]
        ) { $0.int(0) }
        guard taken.isEmpty else { throw PasteboardError.nameTaken(name) }
    }
}
