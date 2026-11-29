import Foundation

/// Reads the stored text of one entry for the scriptable interface.
struct ScriptEntryReader: Sendable {
    private let database: Database

    init(database: Database) {
        self.database = database
    }

    /// The kind and text of a live entry, or nil for an unknown or deleted ID. A stored kind that
    /// this version does not know comes back as a nil kind, so callers can fail closed.
    func text(forID id: Int64) throws -> (kind: ContentKind?, text: String)? {
        try database.read { connection in
            try connection.query(
                "SELECT kind, text FROM contents WHERE id = ? AND deleted_at IS NULL", [.int(id)]
            ) { row in
                (kind: ContentKind(rawValue: row.text(0)), text: row.text(1))
            }.first
        }
    }
}
