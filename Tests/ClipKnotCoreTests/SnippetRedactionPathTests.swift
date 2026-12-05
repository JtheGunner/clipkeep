import Foundation
import Testing

@testable import ClipKnotCore

/// Every way into the collection redacts a whole value, not only its first fragment.
@Suite struct SnippetRedactionPathTests {
    /// Fake values, assembled at runtime so no secret-shaped literal sits in the repository.
    private static let phrase = "Tr0ub" + "4dor correct horse"
    private static let original = "DB_PASSWORD=\"\(phrase)\" ./scripts/test.sh --filter Core"
    private static let redacted = "DB_PASSWORD=\"<VALUE>\" ./scripts/test.sh --filter Core"

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let snippets: SnippetStore
        let creator: SnippetCreator

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            snippets = SnippetStore(database: database)
            creator = SnippetCreator(store: snippets)
        }

        func only() throws -> Snippet {
            let all = try snippets.list(limit: 10)
            try #require(all.count == 1)
            return all[0]
        }

        func expectNoTrace() throws {
            let snippet = try only()
            #expect(!snippet.searchText.contains("horse"))
            #expect(try snippets.search("horse", limit: 10).isEmpty)
        }
    }

    @Test func autoCaptureStoresTheWholeValueRedacted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let capture = SnippetCapture(
            store: fixture.snippets, control: SnippetCaptureControl(),
            onError: { Issue.record($0) })

        capture.capture(text: Self.original, context: CopyContext(), at: Date())

        #expect(try fixture.only().text == Self.redacted)
        try fixture.expectNoTrace()
    }

    @Test func creatingEditingCommentingAndFilingRedactTheWholeValue() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }

        _ = try fixture.creator.create(
            text: Self.original, language: .shell, comment: "password=\"\(Self.phrase)\"")
        let created = try fixture.only()
        #expect(created.text == Self.redacted)
        #expect(created.comment == "password=\"<VALUE>\"")

        let variant = try #require(try fixture.snippets.variants(of: created.id).first)
        let edited = "DB_PASSWORD=Abc" + "123!x;RestOfIt99 ./run.sh"
        #expect(try fixture.creator.editText(ofVariant: variant.id, to: edited) == .saved)
        #expect(try fixture.only().text == "DB_PASSWORD=<VALUE> ./run.sh")

        #expect(
            try fixture.creator.setComment(id: created.id, comment: "password: \(Self.phrase)")
                == .saved)
        #expect(try fixture.only().comment == "password: <VALUE>")

        #expect(
            try fixture.creator.setTopic(id: created.id, topic: "password=\"\(Self.phrase)\"")
                == .saved)
        #expect(try fixture.only().topicOverride == "password=\"<value>\"")
        try fixture.expectNoTrace()
    }

    @Test func promotionRedactsTheWholeValue() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let clipboard = ContentStore(database: fixture.database)
        let entry = try clipboard.record(text: Self.original, copiedAt: Date(), kind: .text)
        let promoter = SnippetPromoter(database: fixture.database, store: fixture.snippets)

        _ = try promoter.promote(contentID: entry.contentID, language: nil)

        #expect(try fixture.only().text == Self.redacted)
        try fixture.expectNoTrace()
    }

    @Test func backfillRedactsTheWholeValue() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let clipboard = ContentStore(database: fixture.database)
        _ = try clipboard.record(text: Self.original, copiedAt: Date(), kind: .text)

        _ = try SnippetPromoter(database: fixture.database, store: fixture.snippets).backfill()

        #expect(try fixture.only().text == Self.redacted)
        try fixture.expectNoTrace()
    }
}
