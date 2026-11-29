extension Schema {
    /// Sticky notes. Deliberately separate from `contents` and `copy_events`: no clipboard history search,
    /// export, duplicate detection or retention cleanup reads or deletes these rows. The content is
    /// RTF data; the whole database is encrypted, so the notes are encrypted at rest as well.
    static let version17 = Migration(
        version: 17,
        statements: [
            """
            CREATE TABLE notes (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                color INTEGER NOT NULL DEFAULT 0,
                rtf BLOB NOT NULL,
                x REAL NOT NULL,
                y REAL NOT NULL,
                width REAL NOT NULL,
                height REAL NOT NULL,
                is_open INTEGER NOT NULL DEFAULT 1,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            )
            """
        ])
}
