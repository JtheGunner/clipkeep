import Foundation

public struct Note: Sendable, Equatable, Identifiable {
    public let id: Int64
    public var color: NoteColor
    /// The note content as RTF data.
    public var rtf: Data
    public var frame: NoteFrame
    /// Whether the note's window is shown; a closed note stays stored.
    public var isOpen: Bool
    public let createdAt: Date
    public var updatedAt: Date
}

public enum NoteError: Error, Equatable {
    case tooLarge
    case notFound
}

/// Stores sticky notes in the `notes` table of the encrypted database. The table is separate from
/// the clipboard history, so clipboard history searches, exports and cleanups never see a note.
public struct NoteStore: Sendable {
    /// More than any hand-written note; keeps one pasted picture from bloating the database.
    public static let maximumRTFBytes = 5_000_000

    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func create(
        color: NoteColor = .yellow, rtf: Data = Data(), frame: NoteFrame = .standard,
        now: Date = Date()
    ) throws -> Note {
        try validate(rtf)
        let frame = frame.sanitised(screens: [])
        let id = try database.write { connection -> Int64 in
            try connection.execute(
                """
                INSERT INTO notes (color, rtf, x, y, width, height, is_open, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)
                """,
                [
                    .int(Int64(color.rawValue)), .blob(rtf), .double(frame.x), .double(frame.y),
                    .double(frame.width), .double(frame.height), SQLValue(now), SQLValue(now),
                ])
            return connection.lastInsertRowID
        }
        return Note(
            id: id, color: color, rtf: rtf, frame: frame, isOpen: true, createdAt: now,
            updatedAt: now)
    }

    /// All notes, oldest first. A damaged field falls back on its own: an unknown colour to
    /// yellow; the frame is repaired by `NoteFrame.sanitised(screens:)` when the window opens.
    public func all() throws -> [Note] {
        try database.read { connection in
            try connection.query(
                """
                SELECT id, color, rtf, x, y, width, height, is_open, created_at, updated_at
                FROM notes ORDER BY id
                """
            ) { row in
                Note(
                    id: row.int(0), color: NoteColor(storedValue: row.int(1)), rtf: row.blob(2),
                    frame: NoteFrame(
                        x: row.double(3), y: row.double(4), width: row.double(5),
                        height: row.double(6)),
                    isOpen: row.int(7) != 0, createdAt: Date(timeIntervalSince1970: row.double(8)),
                    updatedAt: Date(timeIntervalSince1970: row.double(9)))
            }
        }
    }

    public func setContent(id: Int64, rtf: Data, now: Date = Date()) throws {
        try validate(rtf)
        try update(
            "UPDATE notes SET rtf = ?, updated_at = ? WHERE id = ?",
            [.blob(rtf), SQLValue(now), .int(id)])
    }

    public func setColor(id: Int64, _ color: NoteColor, now: Date = Date()) throws {
        try update(
            "UPDATE notes SET color = ?, updated_at = ? WHERE id = ?",
            [.int(Int64(color.rawValue)), SQLValue(now), .int(id)])
    }

    public func setFrame(id: Int64, _ frame: NoteFrame, now: Date = Date()) throws {
        // A non-finite number would be stored as NULL, which the column refuses.
        let frame = frame.sanitised(screens: [])
        try update(
            "UPDATE notes SET x = ?, y = ?, width = ?, height = ?, updated_at = ? WHERE id = ?",
            [
                .double(frame.x), .double(frame.y), .double(frame.width), .double(frame.height),
                SQLValue(now), .int(id),
            ])
    }

    public func setOpen(id: Int64, _ isOpen: Bool) throws {
        try update(
            "UPDATE notes SET is_open = ? WHERE id = ?", [.int(isOpen ? 1 : 0), .int(id)])
    }

    public func openAll() throws {
        try database.write { try $0.execute("UPDATE notes SET is_open = 1") }
    }

    public func delete(id: Int64) throws {
        try database.write { try $0.execute("DELETE FROM notes WHERE id = ?", [.int(id)]) }
    }

    private func validate(_ rtf: Data) throws {
        guard rtf.count <= Self.maximumRTFBytes else { throw NoteError.tooLarge }
    }

    private func update(_ sql: String, _ parameters: [SQLValue]) throws {
        try database.write { connection in
            try connection.execute(sql, parameters)
            guard connection.changedRowCount > 0 else { throw NoteError.notFound }
        }
    }
}
