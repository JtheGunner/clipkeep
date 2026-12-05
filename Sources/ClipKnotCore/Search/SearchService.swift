import Foundation

/// Searches stored contents. Terms of three or more characters use the trigram index and rank
/// by BM25 scaled by importance; shorter terms fall back to a substring test. Without a query the
/// listing is newest first, or by importance on request.
public struct SearchService: Sendable {
    private static let trigramMinimum = 3
    /// A fully important item scores this much better than an unimportant one with the same BM25.
    /// Multiplying keeps the boost proportional to relevance: it reorders close matches but a
    /// clearly better match still wins, and terms without any relevance signal stay unaffected.
    private static let importanceBoost = 0.5
    private let database: Database
    private let reads: ReadConnection

    /// `reads: .search` is for searching while the user types.
    public init(database: Database, reads: ReadConnection = .writer) {
        self.database = database
        self.reads = reads
    }

    public func search(_ query: String, filter: SearchFilter = SearchFilter()) throws -> [SearchHit]
    {
        guard filter.limit > 0 else { return [] }

        // NUL would end an FTS5 string early; treating it as a separator keeps the query valid.
        let folded = SearchText.fold(query.replacingOccurrences(of: "\u{0}", with: " "))
        let terms = folded.split(whereSeparator: \.isWhitespace).map(String.init)
        let indexed = terms.filter { $0.count >= Self.trigramMinimum }
        let short = terms.filter { $0.count < Self.trigramMinimum }

        // Rank, filter and limit first, then look up the details of the surviving rows only.
        // BM25 is negative (lower is better), so scaling it up pulls important items forward.
        var inner =
            "SELECT c.id, c.text, c.kind, c.last_copied_at, c.importance, c.pinned, c.starred, "
            + "c.kind = 'image' AND c.image_text_state = 1 AND c.image_text <> '' AS has_image_text, "
        inner +=
            indexed.isEmpty
            ? "0.0 AS score\nFROM contents c"
            : "bm25(contents_fts) * (1.0 + \(Self.importanceBoost) * c.importance) AS score\nFROM contents c"
        var parameters: [SQLValue] = []

        if !indexed.isEmpty {
            inner += "\nJOIN contents_fts ON contents_fts.rowid = c.id AND contents_fts MATCH ?"
            parameters.append(.text(indexed.map(Self.quoted).joined(separator: " ")))
        }

        // Deleted items stay hidden until restored.
        var conditions: [String] = ["c.deleted_at IS NULL"]
        for term in short {
            conditions.append("instr(c.search_text, ?) > 0")
            parameters.append(.text(term))
        }
        if let kind = filter.kind {
            conditions.append("c.kind = ?")
            parameters.append(.text(kind))
        }

        if let excluded = filter.excludedKind {
            conditions.append("c.kind != ?")
            parameters.append(.text(excluded))
        }

        if let pasteboardID = filter.pasteboardID {
            conditions.append(
                "c.id IN (SELECT content_id FROM pasteboard_items WHERE pasteboard_id = ?)")
            parameters.append(.int(pasteboardID))
        }

        if let entity = filter.entity {
            conditions.append(
                "c.id IN (SELECT content_id FROM entities WHERE kind = ? AND value = ?)")
            parameters.append(.text(entity.kind))
            parameters.append(.text(entity.value))
        }

        if let isPinned = filter.isPinned {
            conditions.append("c.pinned = ?")
            parameters.append(.int(isPinned ? 1 : 0))
        }
        if let isStarred = filter.isStarred {
            conditions.append("c.starred = ?")
            parameters.append(.int(isStarred ? 1 : 0))
        }

        var eventConditions: [String] = []
        if let appBundleID = filter.appBundleID {
            eventConditions.append("e.app_bundle_id = ?")
            parameters.append(.text(appBundleID))
        }
        if let after = filter.copiedAfter {
            eventConditions.append("e.copied_at >= ?")
            parameters.append(SQLValue(after))
        }
        if let before = filter.copiedBefore {
            eventConditions.append("e.copied_at < ?")
            parameters.append(SQLValue(before))
        }
        if let sessionID = filter.sessionID {
            eventConditions.append("e.session_id = ?")
            parameters.append(.int(sessionID))
        }
        if let topicID = filter.topicID {
            eventConditions.append(
                "e.session_id IN (SELECT id FROM sessions WHERE topic_id = ?)")
            parameters.append(.int(topicID))
        }
        if !eventConditions.isEmpty {
            conditions.append(
                "EXISTS (SELECT 1 FROM copy_events e WHERE e.content_id = c.id AND "
                    + eventConditions.joined(separator: " AND ") + ")")
        }

        if !conditions.isEmpty { inner += "\nWHERE " + conditions.joined(separator: " AND ") }
        let order =
            (filter.pinnedFirst ? "pinned DESC, " : "")
            + (indexed.isEmpty && filter.listingOrder == .importance
                ? "importance DESC, last_copied_at DESC, id DESC"
                : "score, last_copied_at DESC, id DESC")
        inner += "\nORDER BY \(order)\nLIMIT ?"
        parameters.append(.int(Int64(filter.limit)))

        let sql = """
            WITH page AS (\(inner))
            SELECT page.id, page.text, page.kind, page.last_copied_at, page.pinned, page.starred,
                page.has_image_text,
                (SELECT count(*) FROM copy_events WHERE content_id = page.id),
                (SELECT app_name FROM copy_events WHERE content_id = page.id
                    ORDER BY copied_at DESC, id DESC LIMIT 1),
                (SELECT window_title FROM copy_events WHERE content_id = page.id
                    ORDER BY copied_at DESC, id DESC LIMIT 1),
                (SELECT url FROM copy_events WHERE content_id = page.id
                    ORDER BY copied_at DESC, id DESC LIMIT 1)
            FROM page
            ORDER BY \(order)
            """

        return try database.read(from: reads) { connection in
            try connection.query(sql, parameters) { row in
                SearchHit(
                    contentID: row.int(0), text: row.text(1), kind: row.text(2),
                    lastCopiedAt: Date(timeIntervalSince1970: row.double(3)),
                    occurrenceCount: Int(row.int(7)), lastAppName: row.optionalText(8),
                    lastWindowTitle: row.optionalText(9), lastURL: row.optionalText(10),
                    isPinned: row.int(4) != 0, isStarred: row.int(5) != 0,
                    hasImageText: row.int(6) != 0)
            }
        }
    }

    /// The hits for these contents in the order of `ids`; deleted or unknown ones are left out.
    public func hits(ids: [Int64]) throws -> [SearchHit] {
        guard !ids.isEmpty else { return [] }
        let marks = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let sql = """
            SELECT c.id, c.text, c.kind, c.last_copied_at, c.pinned, c.starred,
                c.kind = 'image' AND c.image_text_state = 1 AND c.image_text <> '',
                (SELECT count(*) FROM copy_events WHERE content_id = c.id),
                (SELECT app_name FROM copy_events WHERE content_id = c.id
                    ORDER BY copied_at DESC, id DESC LIMIT 1),
                (SELECT window_title FROM copy_events WHERE content_id = c.id
                    ORDER BY copied_at DESC, id DESC LIMIT 1),
                (SELECT url FROM copy_events WHERE content_id = c.id
                    ORDER BY copied_at DESC, id DESC LIMIT 1)
            FROM contents c WHERE c.id IN (\(marks)) AND c.deleted_at IS NULL
            """
        let found = try database.read(from: reads) { connection in
            try connection.query(sql, ids.map { SQLValue.int($0) }) { row in
                SearchHit(
                    contentID: row.int(0), text: row.text(1), kind: row.text(2),
                    lastCopiedAt: Date(timeIntervalSince1970: row.double(3)),
                    occurrenceCount: Int(row.int(7)), lastAppName: row.optionalText(8),
                    lastWindowTitle: row.optionalText(9), lastURL: row.optionalText(10),
                    isPinned: row.int(4) != 0, isStarred: row.int(5) != 0,
                    hasImageText: row.int(6) != 0)
            }
        }
        let byID = Dictionary(
            found.map { ($0.contentID, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID[$0] }
    }

    /// Wraps a term as an FTS5 string so operators and punctuation in the query stay literal.
    private static func quoted(_ term: String) -> String {
        let escaped = term.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}
