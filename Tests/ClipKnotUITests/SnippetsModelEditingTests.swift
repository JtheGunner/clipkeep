import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

/// Changing the language and the topic of a snippet through the model, which both the detail view
/// and the context menu use.
@MainActor
@Suite struct SnippetsModelEditingTests {
    @MainActor private struct Fixture {
        let store: SnippetStore
        let model: SnippetsModel

        init() throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("SnippetsModelEditingTests-\(UUID().uuidString).db").path
            let database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            store = SnippetStore(database: database)
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("edit-test-\(UUID().uuidString)"))
            model = SnippetsModel(store: store, copyWriter: OwnCopyWriter(pasteboard: pasteboard))
        }

        @discardableResult
        func add(_ text: String, _ language: SnippetLanguage = .shell) throws -> Int64 {
            guard
                case .created(let id) = try SnippetCreator(store: store).create(
                    text: text, language: language, comment: nil)
            else { throw Failure.notCreated }
            return id
        }

        enum Failure: Error { case notCreated }
    }

    @Test func aChosenTopicShowsInTheListAndKeepsTheSelection() throws {
        let fixture = try Fixture()
        let id = try fixture.add("docker compose up -d")
        fixture.model.reload()
        fixture.model.select(id)

        #expect(fixture.model.setTopic("Deployment", ofSnippet: id) == nil)

        #expect(fixture.model.topic(of: try #require(fixture.model.selected)) == "deployment")
        #expect(fixture.model.selectedID == id)
        #expect(fixture.model.detailLine.contains("Thema: deployment"))
        #expect(fixture.model.topics.map(\.name) == ["deployment"])
        #expect(fixture.model.topicSuggestions == ["deployment"])
    }

    @Test func aBlankTopicGoesBackToTheDerivedOne() throws {
        let fixture = try Fixture()
        let id = try fixture.add("docker compose up -d")
        fixture.model.reload()
        fixture.model.setTopic("deployment", ofSnippet: id)

        #expect(fixture.model.setTopic("  ", ofSnippet: id) == nil)

        let snippet = try #require(fixture.model.selected)
        #expect(snippet.topicOverride == nil)
        #expect(fixture.model.topic(of: snippet) == "docker")
        #expect(fixture.model.derivedTopic(of: snippet) == "docker")
    }

    @Test func aTopicChangeThatHidesTheSnippetResetsTheFilters() throws {
        let fixture = try Fixture()
        let id = try fixture.add("docker compose up -d")
        try fixture.add("git log --oneline")
        fixture.model.reload()
        fixture.model.query.topic = "docker"
        #expect(fixture.model.shown.map(\.id) == [id])

        #expect(fixture.model.setTopic("deployment", ofSnippet: id) == nil)

        // The old topic has no snippet left, so its filter is gone and nothing is hidden.
        #expect(fixture.model.query.topic == nil)
        #expect(fixture.model.shown.contains { $0.id == id })
        #expect(fixture.model.selectedID == id)
    }

    @Test func aTopicChangeAwayFromAStillPopulatedFilterClearsItToKeepTheSnippetVisible() throws {
        let fixture = try Fixture()
        let moved = try fixture.add("docker compose up -d")
        try fixture.add("docker ps")
        fixture.model.reload()
        fixture.model.query.topic = "docker"
        fixture.model.select(moved)

        fixture.model.setTopic("deployment", ofSnippet: moved)

        #expect(fixture.model.query.topic == nil)
        #expect(fixture.model.selectedID == moved)
        #expect(fixture.model.shown.contains { $0.id == moved })
    }

    @Test func aTopicChangeKeepsTheFilterWhenTheSnippetStaysVisible() throws {
        let fixture = try Fixture()
        let id = try fixture.add("docker compose up -d")
        try fixture.add("docker ps")
        fixture.model.reload()
        fixture.model.query.topic = "docker"
        fixture.model.select(id)

        fixture.model.setTopic("docker", ofSnippet: id)

        #expect(fixture.model.query.topic == "docker")
        #expect(fixture.model.shown.count == 2)
    }

    @Test func aTopicOnAMissingSnippetIsReported() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la")
        fixture.model.reload()
        _ = try fixture.store.delete(id: id)

        let message = fixture.model.setTopic("late", ofSnippet: id)

        #expect(message == "Das Snippet existiert nicht mehr.")
        #expect(fixture.model.notice == message)
    }

    @Test func theLanguageChangesAndTheSyntaxCheckFollows() throws {
        let fixture = try Fixture()
        let id = try fixture.add("SELECT id FROM users WHERE id = 1")
        fixture.model.reload()
        fixture.model.select(id)

        #expect(fixture.model.changeLanguage(of: id, to: .sql) == nil)

        #expect(fixture.model.selected?.language == .sql)
        #expect(fixture.model.syntaxCheck == .valid)
        #expect(fixture.model.notice == nil)
    }

    @Test func changingToTheSameLanguageIsQuiet() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la")
        fixture.model.reload()

        #expect(fixture.model.changeLanguage(of: id, to: .shell) == nil)

        #expect(fixture.model.notice == nil)
    }

    @Test func aLanguageChangeThatHidesTheSnippetResetsTheFilters() throws {
        let fixture = try Fixture()
        let id = try fixture.add("SELECT id FROM users WHERE id = 1")
        try fixture.add("ls -la")
        fixture.model.reload()
        fixture.model.query.language = .shell
        fixture.model.select(id)
        #expect(fixture.model.selectedID == id)

        #expect(fixture.model.changeLanguage(of: id, to: .sql) == nil)

        #expect(fixture.model.query.language == nil)
        #expect(fixture.model.selectedID == id)
        #expect(fixture.model.shown.contains { $0.id == id })
    }

    @Test func aCollisionIsReportedAndOffersTheExistingSnippet() throws {
        let fixture = try Fixture()
        let existing = try fixture.add("SELECT id FROM users WHERE id = 1", .sql)
        let moving = try fixture.add("SELECT id FROM users WHERE id = 2", .shell)
        fixture.model.reload()
        fixture.model.query.language = .shell
        fixture.model.select(moving)

        let message = try #require(fixture.model.changeLanguage(of: moving, to: .sql))

        #expect(message.contains("schon diesen Aufbau"))
        #expect(fixture.model.notice == message)
        #expect(fixture.model.collidingSnippetID == existing)
        #expect(try fixture.store.snippet(id: moving)?.language == .shell)
        #expect(try fixture.store.count() == 2)

        // The existing snippet is hidden by the language filter; showing it clears the filter.
        fixture.model.showCollidingSnippet()
        #expect(fixture.model.selectedID == existing)
        #expect(fixture.model.query.language == nil)
        #expect(fixture.model.collidingSnippetID == nil)
        #expect(fixture.model.notice == nil)
    }

    @Test func selectingAnotherSnippetForgetsTheCollision() throws {
        let fixture = try Fixture()
        try fixture.add("SELECT id FROM users WHERE id = 1", .sql)
        let moving = try fixture.add("SELECT id FROM users WHERE id = 2", .shell)
        fixture.model.reload()
        fixture.model.changeLanguage(of: moving, to: .sql)
        #expect(fixture.model.collidingSnippetID != nil)

        fixture.model.select(moving)

        #expect(fixture.model.collidingSnippetID == nil)
    }

    @Test func variantsThatWouldDivergeBlockTheChange() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ssh alpha")
        _ = try fixture.store.add(text: "ssh beta", language: .shell, origin: .auto, appName: nil)
        fixture.model.reload()
        try #require(fixture.model.all.first?.variantCount == 2)

        let message = try #require(fixture.model.changeLanguage(of: id, to: .sql))

        #expect(message.contains("nicht mehr denselben Aufbau"))
        #expect(fixture.model.collidingSnippetID == nil)
        #expect(try fixture.store.snippet(id: id)?.language == .shell)
    }

    @Test func aLanguageChangeOnAMissingSnippetIsReported() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la")
        fixture.model.reload()
        _ = try fixture.store.delete(id: id)

        #expect(
            fixture.model.changeLanguage(of: id, to: .sql) == "Das Snippet existiert nicht mehr.")
    }

    @Test func aPendingCommentIsSavedBeforeTheChange() throws {
        let fixture = try Fixture()
        let id = try fixture.add("docker compose up -d")
        fixture.model.reload()
        fixture.model.select(id)
        fixture.model.commentDraft = "mein Kommentar"

        #expect(fixture.model.setTopic("deployment", ofSnippet: id) == nil)

        #expect(try fixture.store.snippet(id: id)?.comment == "mein Kommentar")
        #expect(fixture.model.commentDraft == "mein Kommentar")
    }
}
