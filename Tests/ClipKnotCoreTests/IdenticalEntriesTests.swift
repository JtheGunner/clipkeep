import Foundation
import Testing

@testable import ClipKnotCore

/// CLIPK-124: the same text, image or snippet is never stored twice.
@Suite struct IdenticalEntriesTests {
    private static let composed = "caf\u{00E9}"
    private static let decomposed = "cafe\u{0301}"

    private func contentCount(_ database: Database) throws -> Int64 {
        try database.read { try $0.query("SELECT count(*) FROM contents") { $0.int(0) } }[0]
    }

    @Test func canonicalHashUnifiesCompositionAndLineEndings() {
        #expect(
            ContentHashing.canonicalHash(Self.composed)
                == ContentHashing.canonicalHash(Self.decomposed))
        #expect(
            ContentHashing.canonicalHash("a\r\nb\rc") == ContentHashing.canonicalHash("a\nb\nc"))
    }

    @Test func canonicalHashKeepsCaseAndEdgeWhitespaceDistinct() {
        #expect(ContentHashing.canonicalHash("Foo") != ContentHashing.canonicalHash("foo"))
        #expect(ContentHashing.canonicalHash("foo") != ContentHashing.canonicalHash("foo\n"))
        #expect(ContentHashing.canonicalHash("foo") != ContentHashing.canonicalHash(" foo"))
    }

    @Test(arguments: [
        ("caf\u{00E9}", "cafe\u{0301}"),
        ("one\ntwo", "one\r\ntwo"),
        ("one\ntwo", "one\rtwo"),
        ("same text", "same text"),
    ])
    func equivalentTextsAreOneEntry(first: String, second: String) throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)

        let one = try store.record(text: first)
        let two = try store.record(text: second)

        #expect(one.contentID == two.contentID)
        #expect(!two.isNewContent)
        #expect(try contentCount(database) == 1)
        #expect(try store.occurrenceCount(contentID: one.contentID) == 2)
    }

    @Test func storedTextStaysAsCopied() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)

        _ = try store.record(text: Self.decomposed)
        _ = try store.record(text: Self.composed)

        let texts = try database.read { try $0.query("SELECT text FROM contents") { $0.text(0) } }
        #expect(texts == [Self.decomposed])
    }

    @Test func rapidIdenticalCopiesAreOneEntry() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)

        DispatchQueue.concurrentPerform(iterations: 24) { index in
            _ = try? store.record(text: index.isMultiple(of: 2) ? Self.composed : Self.decomposed)
        }

        #expect(try contentCount(database) == 1)
    }

    @Test func sameImageTwiceIsOneEntry() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3, 4])
        let image = PasteboardImage(data: png, format: .png)

        let one = try store.recordImage(image)
        let two = try store.recordImage(image)

        #expect(one.contentID == two.contentID)
        #expect(try contentCount(database) == 1)
    }

    @Test func equivalentSnippetsAreOneVariant() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = SnippetStore(database: database)

        _ = try store.add(
            text: "echo caf\u{00E9}", language: .shell, origin: .auto, appName: nil)
        _ = try store.add(
            text: "echo cafe\u{0301}", language: .shell, origin: .auto, appName: nil)
        _ = try store.add(
            text: "echo caf\u{00E9}", language: .shell, origin: .auto, appName: nil)

        let variants = try database.read {
            try $0.query("SELECT copy_count FROM snippet_variants") { $0.int(0) }
        }
        #expect(variants == [3])
        #expect(try store.count() == 1)
    }

    // MARK: Migration

    /// Puts a fully migrated database back to the schema of version 21: the columns added by
    /// later migrations go, so running the migrator again does not add them twice.
    private func rewindToVersion21(_ connection: Connection) throws {
        try connection.execute("ALTER TABLE snippets DROP COLUMN topic_override")
        try connection.execute("PRAGMA user_version = 21")
    }

    private func insertLegacyContent(
        _ connection: Connection, text: String, firstSeen: Double, pinned: Int = 0,
        starred: Int = 0, feedback: Int = 0, deletedAt: Double? = nil
    ) throws -> Int64 {
        try connection.execute(
            """
            INSERT INTO contents
                (hash, normalized_hash, text, first_seen_at, last_copied_at, pinned, starred,
                 feedback, deleted_at, search_text)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [
                .text(ContentHashing.exactHash(text)), .text(ContentHashing.normalizedHash(text)),
                .text(text), .double(firstSeen), .double(firstSeen), .int(Int64(pinned)),
                .int(Int64(starred)), .int(Int64(feedback)),
                deletedAt.map { .double($0) } ?? .null, .text(SearchText.fold(text)),
            ])
        return try connection.query("SELECT last_insert_rowid()") { $0.int(0) }[0]
    }

    private func insertEvent(_ connection: Connection, content: Int64, at time: Double) throws {
        try connection.execute(
            "INSERT INTO copy_events (content_id, copied_at) VALUES (?, ?)",
            [.int(content), .double(time)])
    }

    @Test func migrationMergesExistingDuplicatesAndKeepsTheirData() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let (oldest, newer, unrelated) = try database.write { connection in
            let oldest = try insertLegacyContent(
                connection, text: Self.composed, firstSeen: 10, feedback: 1)
            let newer = try insertLegacyContent(
                connection, text: Self.decomposed, firstSeen: 20, pinned: 1, starred: 1,
                feedback: 2)
            let unrelated = try insertLegacyContent(connection, text: "other", firstSeen: 30)
            try insertEvent(connection, content: oldest, at: 10)
            try insertEvent(connection, content: newer, at: 20)
            try insertEvent(connection, content: newer, at: 25)
            try insertEvent(connection, content: unrelated, at: 30)
            try connection.execute(
                """
                INSERT INTO feedback_events
                    (content_id, action, created_at, kind, importance, copy_count)
                VALUES (?, 'pin', 21, 'text', 0, 2)
                """, [.int(newer)])
            try rewindToVersion21(connection)
            return (oldest, newer, unrelated)
        }

        try Schema.migrator.migrate(database)

        let contents = try database.read {
            try $0.query(
                "SELECT id, hash, pinned, starred, feedback, first_seen_at, last_copied_at FROM contents ORDER BY id"
            ) {
                (
                    id: $0.int(0), hash: $0.text(1), pinned: $0.int(2), starred: $0.int(3),
                    feedback: $0.int(4), first: $0.double(5), last: $0.double(6)
                )
            }
        }
        #expect(contents.map(\.id) == [oldest, unrelated])
        #expect(contents[0].hash == ContentHashing.canonicalHash(Self.composed))
        #expect(contents[0].pinned == 1)
        #expect(contents[0].starred == 1)
        #expect(contents[0].feedback == 3)
        #expect(contents[0].first == 10)
        #expect(contents[0].last == 25)
        #expect(contents[1].hash == ContentHashing.canonicalHash("other"))
        let eventOwners = try database.read {
            try $0.query(
                "SELECT content_id, count(*) FROM copy_events GROUP BY content_id ORDER BY 1"
            ) {
                ($0.int(0), $0.int(1))
            }
        }
        #expect(eventOwners.map(\.0) == [oldest, unrelated])
        #expect(eventOwners.map(\.1) == [3, 1])
        let feedbackOwner = try database.read {
            try $0.query("SELECT content_id FROM feedback_events") { $0.int(0) }
        }
        #expect(feedbackOwner == [oldest])
        #expect(newer != oldest)
    }

    @Test func migrationBringsBackADeletedKeeperWhenTheDuplicateWasInUse() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        try database.write { connection in
            _ = try insertLegacyContent(
                connection, text: Self.composed, firstSeen: 10, deletedAt: 15)
            _ = try insertLegacyContent(connection, text: Self.decomposed, firstSeen: 20)
            try rewindToVersion21(connection)
        }

        try Schema.migrator.migrate(database)

        let deleted = try database.read {
            try $0.query("SELECT deleted_at FROM contents") { $0.isNull(0) }
        }
        #expect(deleted == [true])
    }

    @Test func migrationIsRepeatableAndLeavesCanonicalRowsAlone() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        try database.write { connection in
            _ = try insertLegacyContent(connection, text: Self.composed, firstSeen: 10)
            _ = try insertLegacyContent(connection, text: Self.decomposed, firstSeen: 20)
            try rewindToVersion21(connection)
        }
        try Schema.migrator.migrate(database)
        let once = try database.read {
            try $0.query("SELECT id, hash FROM contents") { ($0.int(0), $0.text(1)) }
        }

        try database.write { try rewindToVersion21($0) }
        try Schema.migrator.migrate(database)

        let twice = try database.read {
            try $0.query("SELECT id, hash FROM contents") { ($0.int(0), $0.text(1)) }
        }
        #expect(once.count == 1)
        #expect(once.map(\.0) == twice.map(\.0))
        #expect(once.map(\.1) == twice.map(\.1))
    }

    @Test func migrationMergesSnippetVariants() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = SnippetStore(database: database)
        _ = try store.add(
            text: "echo caf\u{00E9}", language: .shell, origin: .auto, appName: nil)
        try database.write { connection in
            // The state before this change: a second variant under the exact byte hash.
            let decomposed = "echo cafe\u{0301}"
            let snippetID = try connection.query("SELECT id FROM snippets") { $0.int(0) }[0]
            try connection.execute(
                """
                INSERT INTO snippet_variants
                    (snippet_id, text, hash, origin, created_at, last_copied_at, copy_count)
                VALUES (?, ?, ?, 'auto', 99, 99, 2)
                """,
                [.int(snippetID), .text(decomposed), .text(ContentHashing.exactHash(decomposed))])
            try rewindToVersion21(connection)
        }

        try Schema.migrator.migrate(database)

        let variants = try database.read {
            try $0.query("SELECT text, copy_count FROM snippet_variants") {
                ($0.text(0), $0.int(1))
            }
        }
        #expect(variants.count == 1)
        #expect(variants[0].0 == "echo caf\u{00E9}")
        #expect(variants[0].1 == 3)
    }
}
