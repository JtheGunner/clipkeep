import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct SnippetsModelCommentDraftTests {
    private static let rejected = "DB_PASSWORD=hunter2hunter2"
    private static let refusal =
        "Der Kommentar enthält ein Geheimnis, das nicht entfernt werden konnte."
    private static let leaving = refusal + " Der Entwurf bleibt beim vorherigen Snippet."

    @MainActor private struct Fixture {
        let store: SnippetStore
        let model: SnippetsModel
        let first: Int64
        let second: Int64

        init() throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("SnippetCommentDraftTests-\(UUID().uuidString).db").path
            let database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            store = SnippetStore(database: database)
            // An anonymiser that lets the value through simulates a redaction that missed a
            // secret, so the comment is refused.
            let lenient = SnippetAnonymizer(
                detector: SecretDetector(
                    allowedHashes: [ContentHashing.exactHash("hunter2hunter2")]))
            let pasteboard = NSPasteboard(
                name: NSPasteboard.Name("comment-draft-test-\(UUID().uuidString)"))
            model = SnippetsModel(
                store: store, copyWriter: OwnCopyWriter(pasteboard: pasteboard),
                creator: SnippetCreator(store: store, anonymizer: lenient))
            first = try Self.add("ls -la", .shell, to: store)
            second = try Self.add("SELECT 1;", .sql, to: store)
            model.reload()
            model.select(first)
        }

        private static func add(
            _ text: String, _ language: SnippetLanguage, to store: SnippetStore
        ) throws -> Int64 {
            let outcome = try SnippetCreator(store: store).create(
                text: text, language: language, comment: nil)
            guard case .created(let id) = outcome else { throw Failure.notCreated }
            return id
        }

        enum Failure: Error { case notCreated }

        func comment(of id: Int64) throws -> String? { try store.snippet(id: id)?.comment }
    }

    @Test func aRejectedCommentStaysWithItsSnippetWhenTheRowChanges() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected

        fixture.model.select(fixture.second)

        #expect(fixture.model.commentDraft == "")
        #expect(fixture.model.notice == Self.leaving)
        #expect(fixture.model.unsavedCommentCount == 1)
        #expect(try fixture.comment(of: fixture.first) == nil)
        #expect(try fixture.comment(of: fixture.second) == nil)

        fixture.model.select(fixture.first)

        #expect(fixture.model.commentDraft == Self.rejected)
        #expect(fixture.model.notice == Self.refusal)
        #expect(try fixture.comment(of: fixture.first) == nil)
    }

    @Test func aRejectedCommentSurvivesAFilterThatHidesItsSnippet() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected

        fixture.model.query.language = .sql

        #expect(fixture.model.selectedID == nil)
        #expect(fixture.model.commentDraft == "")
        #expect(fixture.model.notice == Self.leaving)
        #expect(fixture.model.unsavedCommentCount == 1)
        fixture.model.query.language = nil
        fixture.model.select(fixture.first)
        #expect(fixture.model.commentDraft == Self.rejected)
        #expect(fixture.model.notice == Self.refusal)
    }

    @Test func aRejectedCommentSurvivesAddingASnippet() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected

        #expect(fixture.model.create(text: "make all", language: .shell, comment: "") == nil)

        #expect(fixture.model.selectedID != fixture.first)
        #expect(fixture.model.commentDraft == "")
        #expect(fixture.model.notice == Self.leaving)
        fixture.model.select(fixture.first)
        #expect(fixture.model.commentDraft == Self.rejected)
    }

    @Test func aRejectedCommentSurvivesGoingToTheExistingSnippet() throws {
        let fixture = try Fixture()
        _ = fixture.model.create(
            text: "SELECT id FROM users WHERE id = 1", language: .sql, comment: "")
        let existing = try #require(fixture.model.selectedID)
        _ = fixture.model.create(
            text: "SELECT id FROM users WHERE id = 2", language: .shell, comment: "")
        let moving = try #require(fixture.model.selectedID)
        fixture.model.changeLanguage(of: moving, to: .sql)
        #expect(fixture.model.collidingSnippetID == existing)
        fixture.model.commentDraft = Self.rejected

        fixture.model.showCollidingSnippet()

        #expect(fixture.model.selectedID == existing)
        #expect(fixture.model.commentDraft == "")
        #expect(fixture.model.notice == Self.leaving)
        fixture.model.select(moving)
        #expect(fixture.model.commentDraft == Self.rejected)
        #expect(try fixture.comment(of: moving) == nil)
    }

    @Test func goingToTheExistingSnippetSavesThePendingComment() throws {
        let fixture = try Fixture()
        _ = fixture.model.create(
            text: "SELECT id FROM users WHERE id = 1", language: .sql, comment: "")
        _ = fixture.model.create(
            text: "SELECT id FROM users WHERE id = 2", language: .shell, comment: "")
        let moving = try #require(fixture.model.selectedID)
        fixture.model.changeLanguage(of: moving, to: .sql)
        fixture.model.commentDraft = "vor dem Wechsel"

        fixture.model.showCollidingSnippet()

        #expect(try fixture.comment(of: moving) == "vor dem Wechsel")
        #expect(fixture.model.commentDraft == "")
        #expect(fixture.model.unsavedCommentCount == 0)
    }

    @Test func aReloadKeepsARejectedComment() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected
        fixture.model.reload()
        #expect(fixture.model.commentDraft == Self.rejected)
        #expect(fixture.model.notice == Self.refusal)
        #expect(fixture.model.unsavedCommentCount == 1)
    }

    @Test func aFixedCommentIsSavedAndTheDraftIsGone() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected
        fixture.model.select(fixture.second)
        fixture.model.select(fixture.first)

        fixture.model.commentDraft = "ohne Geheimnis"
        fixture.model.select(fixture.second)

        #expect(try fixture.comment(of: fixture.first) == "ohne Geheimnis")
        #expect(fixture.model.unsavedCommentCount == 0)
        #expect(fixture.model.notice == nil)
        fixture.model.select(fixture.first)
        #expect(fixture.model.commentDraft == "ohne Geheimnis")
    }

    @Test(arguments: ["", "   ", "gespeichert"])
    func anEmptiedOrRevertedCommentDropsTheDraft(text: String) throws {
        let fixture = try Fixture()
        if text == "gespeichert" {
            fixture.model.commentDraft = text
            fixture.model.commitComment()
        }
        fixture.model.commentDraft = Self.rejected
        fixture.model.commitComment()
        #expect(fixture.model.unsavedCommentCount == 1)

        fixture.model.commentDraft = text
        fixture.model.select(fixture.second)

        #expect(fixture.model.unsavedCommentCount == 0)
        #expect(fixture.model.notice == nil)
        fixture.model.select(fixture.first)
        #expect(fixture.model.commentDraft == text.trimmingCharacters(in: .whitespaces))
        #expect(fixture.model.notice == nil)
    }

    @Test func deletingTheSnippetDropsTheDraft() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected
        fixture.model.commitComment()

        fixture.model.deleteSelected()

        #expect(fixture.model.unsavedCommentCount == 0)
    }

    @Test func aSnippetDeletedElsewhereDropsItsDraft() throws {
        let fixture = try Fixture()
        fixture.model.commentDraft = Self.rejected
        fixture.model.select(fixture.second)
        _ = try fixture.store.delete(id: fixture.first)

        fixture.model.reload()

        #expect(fixture.model.unsavedCommentCount == 0)
    }

    @Test func anUncommittedEditCountsAsUnsaved() throws {
        let fixture = try Fixture()
        #expect(fixture.model.unsavedCommentCount == 0)
        fixture.model.commentDraft = "halb getippt"
        #expect(fixture.model.unsavedCommentCount == 1)
        fixture.model.commitComment()
        #expect(fixture.model.unsavedCommentCount == 0)
    }
}
