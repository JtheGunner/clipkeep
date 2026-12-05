import Foundation
import Testing

@testable import ClipKnotCore

/// Cleaning what earlier versions stored: a placeholder followed by the rest of the value.
@Suite struct SnippetRemainderCleanupTests {
    private static let leftOver = "DB_PASSWORD=\"<VALUE> correct horse\" ./run.sh"
    private static let clean = "DB_PASSWORD=\"<VALUE>\" ./run.sh"

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let snippets: SnippetStore
        let anonymizer = SnippetAnonymizer()
        let start = Date(timeIntervalSince1970: 1_700_000_000)

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            snippets = SnippetStore(database: database)
        }

        /// Stores `text` as it is, the way an earlier version left it.
        @discardableResult
        func store(
            _ text: String, language: SnippetLanguage = .shell, after seconds: Double = 0
        ) throws -> Int64 {
            let outcome = try snippets.add(
                text: text, language: language, origin: .auto, appName: nil,
                at: start.addingTimeInterval(seconds))
            switch outcome {
            case .inserted(let id), .bumped(let id), .unchanged(let id): return id
            case .rejected:
                Issue.record("rejected")
                return 0
            }
        }

        func affected() throws -> Int {
            try snippets.countSnippetsWithRemainders(using: anonymizer)
        }

        @discardableResult
        func cleanUp() throws -> SnippetRemainderReport {
            try snippets.removeRemainders(using: anonymizer)
        }

        func hashes() throws -> [String] {
            try database.read { connection in
                try connection.query("SELECT hash FROM snippet_variants") { $0.text(0) }
            }
        }
    }

    @Test func countingChangesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store(Self.leftOver)
        try fixture.store("ls -la /tmp")

        #expect(try fixture.affected() == 1)
        #expect(try fixture.snippets.snippet(id: id)?.text == Self.leftOver)
    }

    @Test func cleansTextCommentTopicAndSearchText() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store(Self.leftOver)
        _ = try fixture.snippets.setComment(id: id, comment: "password=<VALUE>;staple")
        _ = try fixture.snippets.setTopic(id: id, topic: "password=<VALUE>;battery")

        let report = try fixture.cleanUp()

        #expect(report == SnippetRemainderReport(cleaned: 1, needingReview: 0))
        let snippet = try #require(try fixture.snippets.snippet(id: id))
        #expect(snippet.text == Self.clean)
        #expect(snippet.comment == "password=<VALUE>")
        #expect(snippet.topicOverride == "password=<value>")
        #expect(snippet.shapeHash == SnippetShape.hash(of: Self.clean, language: .shell))
        #expect(try fixture.hashes() == [ContentHashing.canonicalHash(Self.clean)])
        for word in ["horse", "staple", "battery"] {
            #expect(!snippet.searchText.contains(word))
            #expect(try fixture.snippets.search(word, limit: 10).isEmpty)
        }
        #expect(try fixture.affected() == 0)
        #expect(try fixture.cleanUp() == SnippetRemainderReport(cleaned: 0, needingReview: 0))
    }

    @Test func aSnippetWithOnlyACommentRemainderIsCounted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.store("ls -la /tmp")
        _ = try fixture.snippets.setComment(id: id, comment: "password=<VALUE>;staple")

        #expect(try fixture.affected() == 1)
        #expect(try fixture.cleanUp().cleaned == 1)
        let snippet = try #require(try fixture.snippets.snippet(id: id))
        #expect(snippet.comment == "password=<VALUE>")
        #expect(snippet.text == "ls -la /tmp")
    }

    @Test func variantsThatBecomeIdenticalAreMerged() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let first = "export DB_PASSWORD=\"<VALUE> correct horse\""
        let second = "export DB_PASSWORD=\"<VALUE> battery staple\""
        let merged = "export DB_PASSWORD=\"<VALUE>\""
        let id = try fixture.store(first)
        try fixture.store(first, after: 10)
        let joined = try fixture.store(second, after: 20)
        #expect(joined == id)

        #expect(try fixture.cleanUp() == SnippetRemainderReport(cleaned: 1, needingReview: 0))

        let variants = try fixture.snippets.variants(of: id)
        #expect(variants.map(\.text) == [merged])
        #expect(variants.first?.copyCount == 3)
        #expect(variants.first?.createdAt == fixture.start)
        #expect(variants.first?.lastCopiedAt == fixture.start.addingTimeInterval(20))
        let snippet = try #require(try fixture.snippets.snippet(id: id))
        #expect(snippet.copyCount == 3)
        #expect(snippet.variantCount == 1)
        #expect(snippet.shapeHash == SnippetShape.hash(of: merged, language: .shell))
    }

    @Test func aTextAnotherSnippetHoldsIsLeftForReview() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let kept = try fixture.store(Self.clean, language: .plaintext)
        let leftOver = try fixture.store(Self.leftOver, language: .plaintext)

        #expect(try fixture.cleanUp() == SnippetRemainderReport(cleaned: 0, needingReview: 1))

        #expect(try fixture.snippets.count() == 2)
        #expect(try fixture.snippets.snippet(id: kept)?.text == Self.clean)
        #expect(try fixture.snippets.snippet(id: leftOver)?.text == Self.leftOver)
    }

    @Test func theShapeStaysWhenAnotherSnippetHoldsTheNewOne() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let owner = try fixture.store("export DB_PASSWORD=\"<VALUE>\"")
        let id = try fixture.store("export DB_PASSWORD='<VALUE> horse'")
        #expect(owner != id)
        let before = try #require(try fixture.snippets.snippet(id: id)).shapeHash
        let cleaned = "export DB_PASSWORD='<VALUE>'"
        // Give the owner the very shape the cleaned text has.
        let taken = SnippetShape.hash(of: cleaned, language: .shell)
        try fixture.database.write { connection in
            try connection.execute(
                "UPDATE snippets SET shape_hash = ? WHERE id = ?", [.text(taken), .int(owner)])
        }

        #expect(try fixture.cleanUp().cleaned == 1)

        let snippet = try #require(try fixture.snippets.snippet(id: id))
        #expect(snippet.text == cleaned)
        #expect(snippet.shapeHash == before)
        #expect(try fixture.snippets.count() == 2)
    }

    @Test func importingABackupCleansRemainders() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let date = fixture.start
        var document = ExportDocument(
            exportedAt: date, withheldSecrets: 0, clipboard: [], snippets: [], notes: [],
            pasteboards: [], templates: [])
        document.snippets = [
            ExportDocument.Snippet(
                language: "shell", origin: "auto", createdAt: date,
                variants: [
                    ExportDocument.Variant(
                        text: Self.leftOver, origin: "auto", createdAt: date,
                        lastCopiedAt: date, copyCount: 1)
                ])
        ]
        let importer = BackupImporter(database: fixture.database)

        #expect(try importer.run(document).snippets == 1)
        #expect(try importer.run(document).snippets == 0)

        #expect(try fixture.snippets.list(limit: 10).map(\.text) == [Self.clean])
    }
}
