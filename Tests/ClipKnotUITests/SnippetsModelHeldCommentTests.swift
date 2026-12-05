import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

/// What happens to a held comment draft when the app quits, when its snippet goes away and when
/// the user gives it up.
@MainActor
@Suite struct SnippetsModelHeldCommentTests {
    private static let rejected = "DB_PASSWORD=hunter2hunter2"
    private static let conflict =
        "Der Kommentar wurde nicht gespeichert, weil das Snippet inzwischen einen anderen Kommentar hat."

    @MainActor private struct Fixture {
        let database: Database
        let store: SnippetStore
        let creator: SnippetCreator
        let model: SnippetsModel
        let first: Int64
        let second: Int64

        init() throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("HeldCommentTests-\(UUID().uuidString).db").path
            database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            store = SnippetStore(database: database)
            let lenient = SnippetAnonymizer(
                detector: SecretDetector(
                    allowedHashes: [ContentHashing.exactHash("hunter2hunter2")]))
            creator = SnippetCreator(store: store, anonymizer: lenient)
            let pasteboard = NSPasteboard(
                name: NSPasteboard.Name("held-comment-test-\(UUID().uuidString)"))
            model = SnippetsModel(
                store: store, copyWriter: OwnCopyWriter(pasteboard: pasteboard), creator: creator)
            first = try Self.add("ls -la", .shell, with: creator)
            second = try Self.add("SELECT 1;", .sql, with: creator)
            model.reload()
            model.select(first)
        }

        private static func add(
            _ text: String, _ language: SnippetLanguage, with creator: SnippetCreator
        ) throws -> Int64 {
            let outcome = try creator.create(text: text, language: language, comment: nil)
            guard case .created(let id) = outcome else { throw Failure.notCreated }
            return id
        }

        enum Failure: Error { case notCreated }

        func comment(of id: Int64) throws -> String? { try store.snippet(id: id)?.comment }

        /// Every write of a comment fails until `allowCommentWrites()`.
        func failCommentWrites() throws {
            try database.write {
                try $0.execute(
                    """
                    CREATE TRIGGER refuse_comment BEFORE UPDATE OF comment ON snippets
                    BEGIN SELECT RAISE(ABORT, 'refused'); END
                    """)
            }
        }

        func allowCommentWrites() throws {
            try database.write { try $0.execute("DROP TRIGGER refuse_comment") }
        }

        /// A comment draft of the first snippet that failed to save.
        func holdFailedDraft(_ text: String = "mein Entwurf") throws {
            try failCommentWrites()
            model.commentDraft = text
            model.commitComment()
            try allowCommentWrites()
        }
    }

    @Test func aFailedCommentOfAnotherSnippetIsSavedBeforeQuitting() throws {
        let fixture = try Fixture()
        try fixture.failCommentWrites()
        fixture.model.commentDraft = "mein Entwurf"
        fixture.model.select(fixture.second)
        #expect(fixture.model.unsavedCommentCount == 1)
        try fixture.allowCommentWrites()

        fixture.model.saveBeforeQuit()

        #expect(try fixture.comment(of: fixture.first) == "mein Entwurf")
        #expect(fixture.model.unsavedCommentCount == 0)
        #expect(fixture.model.selectedID == fixture.second)
    }

    @Test func aCommentThatStillFailsIsCounted() throws {
        let fixture = try Fixture()
        try fixture.failCommentWrites()
        fixture.model.commentDraft = "mein Entwurf"
        fixture.model.select(fixture.second)

        fixture.model.saveBeforeQuit()

        #expect(fixture.model.unsavedCommentCount == 1)
        fixture.model.select(fixture.first)
        #expect(fixture.model.commentDraft == "mein Entwurf")
    }

    @Test func aRejectedCommentStaysRejected() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected
        fixture.model.select(fixture.second)

        fixture.model.saveBeforeQuit()

        #expect(try fixture.comment(of: fixture.first) == nil)
        #expect(fixture.model.unsavedCommentCount == 1)
    }

    @Test(arguments: [true, false])
    func aNewerStoredCommentIsNotOverwritten(isSelected: Bool) throws {
        let fixture = try Fixture()
        try fixture.holdFailedDraft()
        if !isSelected {
            try fixture.failCommentWrites()
            fixture.model.select(fixture.second)
            try fixture.allowCommentWrites()
        }
        _ = try fixture.creator.setComment(id: fixture.first, comment: "neuer")

        fixture.model.saveBeforeQuit()
        fixture.model.reload()
        fixture.model.saveBeforeQuit()

        #expect(try fixture.comment(of: fixture.first) == "neuer")
        #expect(fixture.model.unsavedCommentCount == 1)
        fixture.model.select(fixture.first)
        #expect(fixture.model.commentDraft == "mein Entwurf")
    }

    @Test func editingTheDraftAfterAConflictSavesIt() throws {
        let fixture = try Fixture()
        try fixture.holdFailedDraft()
        _ = try fixture.creator.setComment(id: fixture.first, comment: "neuer")
        #expect(!fixture.model.commitComment())
        #expect(fixture.model.notice == Self.conflict)

        fixture.model.commentDraft = "doch meiner"
        #expect(fixture.model.commitComment())

        #expect(try fixture.comment(of: fixture.first) == "doch meiner")
        #expect(fixture.model.unsavedCommentCount == 0)
    }

    @Test(arguments: [true, false])
    func theDraftOfASnippetDeletedElsewhereIsDroppedBeforeQuitting(isSelected: Bool) throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected
        fixture.model.commitComment()
        if !isSelected { fixture.model.select(fixture.second) }
        // As the palette deletes: straight in the store.
        _ = try fixture.store.delete(id: fixture.first)

        fixture.model.saveBeforeQuit()

        #expect(fixture.model.unsavedCommentCount == 0)
        #expect(fixture.model.shown.map(\.id) == [fixture.second])
    }

    @Test func aFailedReadDropsNoDraft() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected
        fixture.model.select(fixture.second)
        try fixture.database.write {
            try $0.execute("ALTER TABLE snippets RENAME TO snippets_away")
        }

        fixture.model.saveBeforeQuit()

        #expect(fixture.model.unsavedCommentCount == 1)
    }

    @Test func discardingGoesBackToTheStoredCommentWithoutDeletingIt() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = "alt"
        fixture.model.commitComment()
        #expect(!fixture.model.holdsCommentDraft)
        fixture.model.commentDraft = Self.rejected
        #expect(!fixture.model.holdsCommentDraft)
        fixture.model.commitComment()
        #expect(fixture.model.holdsCommentDraft)

        fixture.model.discardCommentDraft()

        #expect(fixture.model.commentDraft == "alt")
        #expect(fixture.model.notice == nil)
        #expect(!fixture.model.holdsCommentDraft)
        #expect(fixture.model.unsavedCommentCount == 0)
        #expect(try fixture.comment(of: fixture.first) == "alt")
        fixture.model.select(fixture.second)
        #expect(fixture.model.notice == nil)
        fixture.model.select(fixture.first)
        #expect(fixture.model.commentDraft == "alt")
    }

    @Test func discardingAfterAConflictShowsTheNewerComment() throws {
        let fixture = try Fixture()
        try fixture.holdFailedDraft()
        _ = try fixture.creator.setComment(id: fixture.first, comment: "neuer")

        fixture.model.discardCommentDraft()

        #expect(fixture.model.commentDraft == "neuer")
        #expect(try fixture.comment(of: fixture.first) == "neuer")
        #expect(fixture.model.unsavedCommentCount == 0)
    }
}
