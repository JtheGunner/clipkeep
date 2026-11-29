import Foundation
import Testing

@testable import ClipKnotCore

/// Editing the language and the topic of a stored snippet.
@Suite struct SnippetEditingTests {
    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: SnippetStore
        let creator: SnippetCreator

        init(anonymizer: SnippetAnonymizer = SnippetAnonymizer()) throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = SnippetStore(database: database)
            creator = SnippetCreator(store: store, anonymizer: anonymizer)
        }

        @discardableResult
        func add(_ text: String, _ language: SnippetLanguage = .shell) throws -> Int64 {
            switch try store.add(text: text, language: language, origin: .auto, appName: nil) {
            case .inserted(let id), .bumped(let id), .unchanged(let id): return id
            case .rejected: throw EditingTestError.rejected
            }
        }

        func snippet(_ id: Int64) throws -> Snippet {
            try #require(try store.snippet(id: id))
        }
    }

    private enum EditingTestError: Error { case rejected }

    // MARK: - Migration

    @Test func migrationAddsTheTopicColumnAndLeavesExistingRowsUnset() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        try Migrator(migrations: Array(Schema.migrations.prefix(22))).migrate(database)
        try database.write { connection in
            try connection.execute(
                """
                INSERT INTO snippets
                    (text, language, origin, search_text, created_at, last_copied_at, copy_count,
                     shape_hash, shape_version)
                VALUES ('ls -la', 'shell', 'auto', 'ls -la', 1, 1, 1, 'x', 1)
                """)
        }

        try Schema.migrator.migrate(database)

        let store = SnippetStore(database: database)
        let migrated = try #require(try store.list(limit: 10).first)
        #expect(migrated.topicOverride == nil)
        #expect(SnippetTopic.of(migrated) == "ls")
    }

    // MARK: - Topic

    @Test func theChosenTopicBeatsTheDerivedOneAndIsNormalised() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("docker compose up -d")

        #expect(try fixture.creator.setTopic(id: id, topic: "  Deployment \n") == .saved)

        let snippet = try fixture.snippet(id)
        #expect(snippet.topicOverride == "deployment")
        #expect(SnippetTopic.of(snippet) == "deployment")
        #expect(SnippetTopic.derived(snippet) == "docker")
    }

    @Test func aTopicEqualToTheDerivedOneIsStoredAnyway() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("docker compose up -d")

        #expect(try fixture.creator.setTopic(id: id, topic: "Docker") == .saved)

        #expect(try fixture.snippet(id).topicOverride == "docker")
    }

    @Test func anEmptyTopicGoesBackToTheDerivedOne() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("docker compose up -d")
        _ = try fixture.creator.setTopic(id: id, topic: "deployment")

        #expect(try fixture.creator.setTopic(id: id, topic: "   ") == .cleared)

        let snippet = try fixture.snippet(id)
        #expect(snippet.topicOverride == nil)
        #expect(SnippetTopic.of(snippet) == "docker")
        #expect(try fixture.creator.setTopic(id: id, topic: "x") == .saved)
        #expect(try fixture.creator.setTopic(id: id, topic: nil) == .cleared)
    }

    @Test func aLongTopicIsCutOff() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("ls -la /a/")

        #expect(
            try fixture.creator.setTopic(id: id, topic: String(repeating: "A", count: 500))
                == .saved)

        #expect(
            try fixture.snippet(id).topicOverride
                == String(repeating: "a", count: SnippetTopic.maximumLength))
    }

    @Test func aTopicWithAResidualSecretIsRefusedAndTheOldOneKept() throws {
        let lenient = SnippetAnonymizer(
            detector: SecretDetector(allowedHashes: [ContentHashing.exactHash("hunter2hunter2")]))
        let fixture = try Fixture(anonymizer: lenient)
        defer { fixture.temp.remove() }
        let id = try fixture.add("ls -la /a/")
        _ = try fixture.creator.setTopic(id: id, topic: "before")

        #expect(
            try fixture.creator.setTopic(id: id, topic: "DB_PASSWORD=hunter2hunter2")
                == .residualSecret)

        #expect(try fixture.snippet(id).topicOverride == "before")
    }

    @Test func aTopicOnAMissingSnippetReportsNotFound() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("ls -la /a/")
        _ = try fixture.store.delete(id: id)

        #expect(try fixture.creator.setTopic(id: id, topic: "late") == .notFound)
    }

    @Test func theTopicIsNotWrittenIntoTheSearchText() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("ls -la /a/")
        let before = try fixture.snippet(id).searchText

        _ = try fixture.creator.setTopic(id: id, topic: "uniquetopic")

        #expect(try fixture.snippet(id).searchText == before)
    }

    @Test func theExplorerListsAndSortsByTheChosenTopic() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let docker = try fixture.add("docker compose up -d")
        let git = try fixture.add("git log --oneline")
        _ = try fixture.creator.setTopic(id: git, topic: "aaa-first")
        let all = try fixture.store.list(limit: 10)

        let topics = SnippetExplorer.topics(in: all, language: nil).map(\.name)
        #expect(Set(topics) == ["docker", "aaa-first"])

        let sorted = SnippetExplorer.apply(
            SnippetExplorerQuery(sortKey: .topic, ascending: true), to: all)
        #expect(sorted.map(\.id) == [git, docker])
        let filtered = SnippetExplorer.apply(SnippetExplorerQuery(topic: "aaa-first"), to: all)
        #expect(filtered.map(\.id) == [git])
        let searched = SnippetExplorer.apply(SnippetExplorerQuery(text: "aaa-first"), to: all)
        #expect(searched.map(\.id) == [git])
    }

    // MARK: - Language

    @Test func changingTheLanguageRecomputesTheShapeAndKeepsTheTopic() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let text = "SELECT id FROM users WHERE id = 1"
        let id = try fixture.add(text, .shell)
        _ = try fixture.creator.setTopic(id: id, topic: "people")
        let before = try fixture.snippet(id)

        #expect(try fixture.creator.changeLanguage(of: id, to: .sql) == .changed)

        let after = try fixture.snippet(id)
        #expect(after.language == .sql)
        #expect(after.shapeHash == SnippetShape.hash(of: text, language: .sql))
        #expect(after.shapeHash != before.shapeHash)
        #expect(after.topicOverride == "people")
        #expect(after.text == text)
    }

    @Test func theSyntaxVerdictFollowsTheNewLanguage() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let text = "SELECT id FROM users WHERE id = 1"
        let id = try fixture.add(text, .shell)

        _ = try fixture.creator.changeLanguage(of: id, to: .sql)

        let language = try fixture.snippet(id).language
        #expect(SnippetValidator.check(text, language: language) == .valid)
    }

    @Test func changingToTheSameLanguageWritesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("ls -la /a/")
        let before = try fixture.snippet(id)

        #expect(try fixture.creator.changeLanguage(of: id, to: .shell) == .unchanged)

        #expect(try fixture.snippet(id) == before)
    }

    @Test func aMissingSnippetReportsNotFound() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("ls -la /a/")
        _ = try fixture.store.delete(id: id)

        #expect(try fixture.creator.changeLanguage(of: id, to: .sql) == .notFound)
    }

    @Test func aCollisionNamesTheExistingSnippetAndChangesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let text = "SELECT id FROM users WHERE id = 1"
        let existing = try fixture.add(text, .sql)
        let moving = try fixture.add(text.replacingOccurrences(of: "= 1", with: "= 2"), .shell)
        let before = try fixture.snippet(moving)

        #expect(
            try fixture.creator.changeLanguage(of: moving, to: .sql) == .shapeTaken(existing))

        #expect(try fixture.snippet(moving) == before)
        #expect(try fixture.store.count() == 2)
    }

    @Test func variantsThatNoLongerShareAShapeBlockTheChange() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        // One structure under shell (the host is a value), two under SQL (words stay literal).
        let id = try fixture.add("ssh alpha")
        #expect(try fixture.add("ssh beta") == id)
        try #require(try fixture.store.variants(of: id).count == 2)
        let before = try fixture.snippet(id)

        #expect(try fixture.creator.changeLanguage(of: id, to: .sql) == .differentShape)

        #expect(try fixture.snippet(id) == before)
    }

    @Test func aNewCaptureWithTheOldShapeCreatesASeparateSnippet() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("ls -la /a/")
        _ = try fixture.creator.changeLanguage(of: id, to: .yaml)

        // The same structure copied again, as shell: nothing matches under that language now.
        let other = try fixture.add("ls -la /b/", .shell)
        #expect(other != id)
        #expect(try fixture.store.count() == 2)

        // The exact same text still matches through its hash and bumps the moved snippet.
        let outcome = try fixture.store.add(
            text: "ls -la /a/", language: .shell, origin: .auto, appName: nil)
        #expect(outcome == .bumped(id))
        #expect(try fixture.store.count() == 2)
    }

    // MARK: - Export and import

    @Test func theChosenTopicSurvivesABackupAndAnOldBackupStillImports() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("docker compose up -d")
        _ = try fixture.creator.setTopic(id: id, topic: "deployment")

        let document = try DataExporter(database: fixture.database)
            .document(includesBinary: false)
        #expect(document.snippets.first?.topic == "deployment")

        let target = try TemporaryDatabase()
        defer { target.remove() }
        let targetDatabase = try target.open()
        _ = try BackupImporter(database: targetDatabase).run(document)
        let imported = try #require(try SnippetStore(database: targetDatabase).list(limit: 5).first)
        #expect(imported.topicOverride == "deployment")

        // A backup written before topics existed has no `topic` key at all.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        var object = try #require(
            JSONSerialization.jsonObject(with: try encoder.encode(document)) as? [String: Any])
        var snippets = try #require(object["snippets"] as? [[String: Any]])
        for index in snippets.indices { snippets[index].removeValue(forKey: "topic") }
        object["snippets"] = snippets
        let oldFile = fixture.temp.directory.appendingPathComponent("old.clipknot-backup")
        try JSONSerialization.data(withJSONObject: object).write(to: oldFile)
        let decoded = try BackupImporter.read(oldFile)
        #expect(decoded.snippets.first?.topic == nil)
    }

    @Test func anImportKeepsATopicTheUserAlreadyChose() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.add("docker compose up -d")
        _ = try fixture.creator.setTopic(id: id, topic: "mine")
        let document = ExportDocument(
            exportedAt: Date(), withheldSecrets: 0, clipboard: [],
            snippets: [
                ExportDocument.Snippet(
                    language: "shell", origin: "auto", appName: nil, comment: nil,
                    topic: "theirs", createdAt: Date(),
                    variants: [
                        ExportDocument.Variant(
                            text: "docker compose up -d --build", origin: "auto", appName: nil,
                            createdAt: Date(), lastCopiedAt: Date(), copyCount: 1)
                    ])
            ], notes: [], pasteboards: [], templates: [])

        _ = try BackupImporter(database: fixture.database).run(document)

        #expect(try fixture.snippet(id).topicOverride == "mine")
    }
}
