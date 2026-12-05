import Foundation

/// What cleaning stored remainders did, counted in snippets.
public struct SnippetRemainderReport: Sendable, Equatable {
    /// Snippets in which a text, the comment or the topic was cleaned.
    public let cleaned: Int
    /// Snippets with a text that was left as it is, because cleaned it would equal a text of
    /// another snippet.
    public let needingReview: Int

    public init(cleaned: Int, needingReview: Int) {
        self.cleaned = cleaned
        self.needingReview = needingReview
    }
}

/// Earlier versions replaced only the start of some values, so a stored snippet can hold a
/// placeholder followed by the rest of the value. This finds and removes those rests in variant
/// texts, comments and topics. It never deletes a snippet.
extension SnippetStore {
    private struct Cleaning {
        let snippetID: Int64
        var variants: [(id: Int64, text: String)] = []
        var comment: String??
        var topic: String??
    }

    /// How many snippets hold a remainder. Changes nothing.
    public func countSnippetsWithRemainders(using anonymizer: SnippetAnonymizer) throws -> Int {
        try database.read { connection in
            try Self.cleanings(connection, using: anonymizer).count
        }
    }

    /// Removes every remainder in one transaction. Variants of one snippet that become identical
    /// are merged.
    public func removeRemainders(
        using anonymizer: SnippetAnonymizer
    ) throws -> SnippetRemainderReport {
        try database.write { connection in
            var cleaned = 0
            var needingReview = 0
            for cleaning in try Self.cleanings(connection, using: anonymizer) {
                var changed = cleaning.comment != nil || cleaning.topic != nil
                var skipped = false
                for variant in cleaning.variants {
                    if try Self.rewrite(
                        connection, variant: variant.id, of: cleaning.snippetID, to: variant.text)
                    {
                        changed = true
                    } else {
                        skipped = true
                    }
                }
                if let comment = cleaning.comment {
                    try connection.execute(
                        "UPDATE snippets SET comment = ? WHERE id = ?",
                        [SQLValue(comment), .int(cleaning.snippetID)])
                }
                if let topic = cleaning.topic {
                    try connection.execute(
                        "UPDATE snippets SET topic_override = ? WHERE id = ?",
                        [SQLValue(topic), .int(cleaning.snippetID)])
                }
                if changed {
                    try Self.refreshAggregates(connection, snippetID: cleaning.snippetID)
                    try Self.refreshShape(connection, snippetID: cleaning.snippetID)
                    cleaned += 1
                }
                if skipped { needingReview += 1 }
            }
            return SnippetRemainderReport(cleaned: cleaned, needingReview: needingReview)
        }
    }

    /// What would change, per snippet, ordered by snippet.
    private static func cleanings(
        _ connection: Connection, using anonymizer: SnippetAnonymizer
    ) throws -> [Cleaning] {
        var bySnippet: [Int64: Cleaning] = [:]

        let variants = try connection.query(
            "SELECT id, snippet_id, text FROM snippet_variants ORDER BY id"
        ) { (id: $0.int(0), snippetID: $0.int(1), text: $0.text(2)) }
        for variant in variants {
            let text = anonymizer.removingRemainders(from: variant.text)
            guard text != variant.text else { continue }
            bySnippet[variant.snippetID, default: Cleaning(snippetID: variant.snippetID)]
                .variants.append((variant.id, text))
        }

        let notes = try connection.query(
            """
            SELECT id, comment, topic_override FROM snippets
            WHERE comment IS NOT NULL OR topic_override IS NOT NULL
            """
        ) { (id: $0.int(0), comment: $0.optionalText(1), topic: $0.optionalText(2)) }
        for note in notes {
            if let comment = note.comment {
                let text = anonymizer.removingRemainders(from: comment)
                if text != comment {
                    bySnippet[note.id, default: Cleaning(snippetID: note.id)].comment =
                        .some(storedComment(text))
                }
            }
            if let topic = note.topic {
                let text = anonymizer.removingRemainders(
                    from: topic, ignoringPlaceholderCase: true)
                if text != topic {
                    bySnippet[note.id, default: Cleaning(snippetID: note.id)].topic =
                        .some(SnippetTopic.normalised(text))
                }
            }
        }
        return bySnippet.values.sorted { $0.snippetID < $1.snippetID }
    }

    /// Gives a variant its cleaned text. A variant of the same snippet that already has it is
    /// merged with this one, keeping the older of the two. Returns false, changing nothing, when
    /// another snippet holds the text.
    private static func rewrite(
        _ connection: Connection, variant id: Int64, of snippetID: Int64, to text: String
    ) throws -> Bool {
        let hash = ContentHashing.canonicalHash(text)
        let existing = try connection.query(
            "SELECT id, snippet_id FROM snippet_variants WHERE hash = ? AND id != ?",
            [.text(hash), .int(id)]
        ) { (id: $0.int(0), snippetID: $0.int(1)) }
        var keeper = id
        if let twin = existing.first {
            guard twin.snippetID == snippetID else { return false }
            let ids = try connection.query(
                "SELECT id FROM snippet_variants WHERE id IN (?, ?) ORDER BY created_at, id",
                [.int(id), .int(twin.id)]
            ) { $0.int(0) }
            keeper = ids.first ?? id
            let duplicate = keeper == id ? twin.id : id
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
            "UPDATE snippet_variants SET text = ?, hash = ? WHERE id = ?",
            [.text(text), .text(hash), .int(keeper)])
        return true
    }

    /// Moves the snippet to the shape of its texts when they all agree on one that no other
    /// snippet has. Otherwise it keeps its shape.
    private static func refreshShape(_ connection: Connection, snippetID: Int64) throws {
        let owner = try connection.query(
            "SELECT language FROM snippets WHERE id = ?", [.int(snippetID)]
        ) { $0.text(0) }
        guard let languageName = owner.first,
            let language = SnippetLanguage(rawValue: languageName)
        else { return }
        let texts = try connection.query(
            "SELECT text FROM snippet_variants WHERE snippet_id = ?", [.int(snippetID)]
        ) { $0.text(0) }
        let shapes = Set(texts.map { SnippetShape.hash(of: $0, language: language) })
        guard shapes.count == 1, let shape = shapes.first else { return }
        let taken = try connection.query(
            "SELECT 1 FROM snippets WHERE language = ? AND shape_hash = ? AND id != ?",
            [.text(languageName), .text(shape), .int(snippetID)]
        ) { $0.int(0) }
        guard taken.isEmpty else { return }
        try connection.execute(
            "UPDATE snippets SET shape_hash = ?, shape_version = ? WHERE id = ?",
            [.text(shape), .int(Int64(SnippetShape.version)), .int(snippetID)])
    }
}
