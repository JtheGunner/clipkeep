import Foundation

/// The Swift part of schema version 22: entries and snippet variants are identified by
/// `ContentHashing.canonicalHash`, so the same text in another Unicode composition or with other
/// line endings is one entry. This rehashes what was stored under the exact byte hash and merges
/// the entries that now collide.
///
/// It touches only rows whose stored hash is the exact hash of their own text; anything else (an
/// image, a hash from another scheme) keeps its hash. It changes nothing when there is nothing
/// to change, so a rerun is harmless.
enum CanonicalHashMigration {
    private struct Change {
        let id: Int64
        let newHash: String
    }

    @Sendable static func run(_ connection: Connection) throws {
        try mergeContents(connection)
        try mergeSnippetVariants(connection)
    }

    // MARK: Contents

    private static func mergeContents(_ connection: Connection) throws {
        let changes = try connection.query(
            "SELECT id, hash, text FROM contents WHERE hash NOT LIKE 'image:%'"
        ) { row -> Change? in
            let hash = row.text(1)
            let text = row.text(2)
            guard hash == ContentHashing.exactHash(text) else { return nil }
            let canonical = ContentHashing.canonicalHash(text)
            return canonical == hash ? nil : Change(id: row.int(0), newHash: canonical)
        }.compactMap { $0 }

        let groups = Dictionary(grouping: changes, by: \.newHash)
        for newHash in groups.keys.sorted() {
            let members = groups[newHash, default: []].map(\.id)
            let existing = try connection.query(
                "SELECT id FROM contents WHERE hash = ?", [.text(newHash)]
            ) { $0.int(0) }
            let ids = try oldestFirst(
                members + existing, table: "contents", dateColumn: "first_seen_at", connection)
            guard let keeper = ids.first else { continue }
            for duplicate in ids.dropFirst() {
                try mergeContent(duplicate, into: keeper, connection)
            }
            try connection.execute(
                "UPDATE contents SET hash = ? WHERE id = ?", [.text(newHash), .int(keeper)])
            if ids.count > 1 {
                try RankingService.refresh(
                    contentID: keeper, in: connection, configuration: .default, now: Date())
            }
        }
    }

    /// Moves everything that belongs to `duplicate` onto `keeper` and deletes `duplicate`.
    /// Rows the keeper already has (same entity, same flavour, same pasteboard) are dropped
    /// with the duplicate, as is a pasteboard shortcut that would clash.
    private static func mergeContent(
        _ duplicate: Int64, into keeper: Int64, _ connection: Connection
    ) throws {
        let ids: [SQLValue] = [.int(keeper), .int(duplicate)]
        for statement in [
            "UPDATE copy_events SET content_id = ?1 WHERE content_id = ?2",
            "UPDATE paste_events SET content_id = ?1 WHERE content_id = ?2",
            "UPDATE feedback_events SET content_id = ?1 WHERE content_id = ?2",
            "UPDATE parked_secrets SET content_id = ?1 WHERE content_id = ?2",
            "UPDATE OR IGNORE entities SET content_id = ?1 WHERE content_id = ?2",
            "UPDATE OR IGNORE content_flavors SET content_id = ?1 WHERE content_id = ?2",
            "UPDATE OR IGNORE pasteboard_items SET content_id = ?1 WHERE content_id = ?2",
            """
            UPDATE OR IGNORE content_links SET content_id = ?1
            WHERE content_id = ?2 AND related_id <> ?1
            """,
            """
            UPDATE OR IGNORE content_links SET related_id = ?1
            WHERE related_id = ?2 AND content_id <> ?1
            """,
            // Marks win when either entry has them; a deleted keeper comes back when the
            // duplicate was still in use.
            """
            UPDATE contents SET
                pinned = max(pinned, (SELECT pinned FROM contents WHERE id = ?2)),
                starred = max(starred, (SELECT starred FROM contents WHERE id = ?2)),
                feedback = feedback + (SELECT feedback FROM contents WHERE id = ?2),
                first_seen_at = min(first_seen_at, (SELECT first_seen_at FROM contents WHERE id = ?2)),
                last_copied_at = max(
                    last_copied_at, (SELECT last_copied_at FROM contents WHERE id = ?2)),
                deleted_at = CASE
                    WHEN deleted_at IS NOT NULL
                        AND (SELECT deleted_at FROM contents WHERE id = ?2) IS NULL THEN NULL
                    ELSE deleted_at
                END
            WHERE id = ?1
            """,
            "DELETE FROM contents WHERE id = ?2",
        ] {
            try connection.execute(statement, ids)
        }
    }

    // MARK: Snippet variants

    private static func mergeSnippetVariants(_ connection: Connection) throws {
        let changes = try connection.query("SELECT id, hash, text FROM snippet_variants") {
            row -> Change? in
            let hash = row.text(1)
            let text = row.text(2)
            guard hash == ContentHashing.exactHash(text) else { return nil }
            let canonical = ContentHashing.canonicalHash(text)
            return canonical == hash ? nil : Change(id: row.int(0), newHash: canonical)
        }.compactMap { $0 }

        let groups = Dictionary(grouping: changes, by: \.newHash)
        for newHash in groups.keys.sorted() {
            let members = groups[newHash, default: []].map(\.id)
            let existing = try connection.query(
                "SELECT id FROM snippet_variants WHERE hash = ?", [.text(newHash)]
            ) { $0.int(0) }
            let ids = try oldestFirst(
                members + existing, table: "snippet_variants", dateColumn: "created_at",
                connection)
            guard let keeper = ids.first else { continue }
            let snippets = try Set(
                ids.flatMap { id in
                    try connection.query(
                        "SELECT snippet_id FROM snippet_variants WHERE id = ?", [.int(id)]
                    ) { $0.int(0) }
                })
            // Variants of different snippets cannot be merged without merging the snippets;
            // they keep their hashes.
            guard snippets.count == 1, let snippetID = snippets.first else { continue }
            for duplicate in ids.dropFirst() {
                try connection.execute(
                    """
                    UPDATE snippet_variants SET
                        copy_count = copy_count
                            + (SELECT copy_count FROM snippet_variants WHERE id = ?2),
                        last_copied_at = max(
                            last_copied_at,
                            (SELECT last_copied_at FROM snippet_variants WHERE id = ?2))
                    WHERE id = ?1
                    """, [.int(keeper), .int(duplicate)])
                try connection.execute(
                    "DELETE FROM snippet_variants WHERE id = ?", [.int(duplicate)])
            }
            try connection.execute(
                "UPDATE snippet_variants SET hash = ? WHERE id = ?", [.text(newHash), .int(keeper)])
            if ids.count > 1 {
                try SnippetStore.refreshAggregates(connection, snippetID: snippetID)
            }
        }
    }

    // MARK: Helpers

    /// `ids` sorted by `dateColumn`, then id, without repeats.
    private static func oldestFirst(
        _ ids: [Int64], table: String, dateColumn: String, _ connection: Connection
    ) throws -> [Int64] {
        let unique = Array(Set(ids))
        let placeholders = unique.map { _ in "?" }.joined(separator: ", ")
        // `table` and `dateColumn` are this file's own constants, never external input.
        return try connection.query(
            "SELECT id FROM \(table) WHERE id IN (\(placeholders)) ORDER BY \(dateColumn), id",
            unique.map { .int($0) }
        ) { $0.int(0) }
    }
}
