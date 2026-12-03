import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct SnippetsModelTests {
    @MainActor private struct Fixture {
        let store: SnippetStore
        let model: SnippetsModel
        let pasteboard: NSPasteboard

        init() throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("SnippetsModelTests-\(UUID().uuidString).db").path
            let database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            store = SnippetStore(database: database)
            pasteboard = NSPasteboard(name: NSPasteboard.Name("snippets-test-\(UUID().uuidString)"))
            model = SnippetsModel(store: store, copyWriter: OwnCopyWriter(pasteboard: pasteboard))
        }

        @discardableResult
        func add(_ text: String, _ language: SnippetLanguage = .shell) throws -> Int64 {
            let creator = SnippetCreator(store: store)
            guard
                case .created(let id) = try creator.create(
                    text: text, language: language, comment: nil)
            else { throw Failure.notCreated }
            return id
        }

        enum Failure: Error { case notCreated }
    }

    @Test func startsEmptyAndExplainsIt() throws {
        let fixture = try Fixture()
        fixture.model.reload()
        #expect(fixture.model.shown.isEmpty)
        #expect(fixture.model.countText == "0 Snippets")
        #expect(fixture.model.emptySelectionMessage.hasPrefix("Noch keine Snippets."))
    }

    @Test func listsEverySnippetAndCountsThem() throws {
        let fixture = try Fixture()
        try fixture.add("ls -la")
        try fixture.add("SELECT 1;", .sql)
        fixture.model.reload()
        #expect(fixture.model.shown.count == 2)
        #expect(fixture.model.countText == "2 Snippets")
    }

    @Test func filtersByLanguageAndText() throws {
        let fixture = try Fixture()
        try fixture.add("ls -la")
        try fixture.add("SELECT name FROM users;", .sql)
        fixture.model.reload()
        fixture.model.query.language = .sql
        #expect(fixture.model.shown.map(\.language) == [.sql])
        #expect(fixture.model.countText == "1 von 2 Snippets")
        fixture.model.query.language = nil
        fixture.model.query.text = "users"
        #expect(fixture.model.shown.count == 1)
        fixture.model.query.text = "gibtesnicht"
        #expect(fixture.model.shown.isEmpty)
        #expect(fixture.model.emptySelectionMessage == "Kein Snippet passt zu den Filtern.")
    }

    @Test func aTopicThatVanishesWithTheLanguageIsDropped() throws {
        let fixture = try Fixture()
        try fixture.add("SELECT name FROM users;", .sql)
        try fixture.add("kubectl get pods")
        fixture.model.reload()
        let sqlTopic = try #require(fixture.model.topics.first { $0.name.contains("users") }?.name)
        fixture.model.query.topic = sqlTopic
        #expect(fixture.model.shown.count == 1)
        fixture.model.query.language = .shell
        #expect(fixture.model.query.topic == nil)
    }

    @Test func selectionFollowsTheSnippetAndDropsWhenFilteredOut() throws {
        let fixture = try Fixture()
        let shellID = try fixture.add("ls -la")
        try fixture.add("SELECT 1;", .sql)
        fixture.model.reload()
        fixture.model.select(shellID)
        #expect(fixture.model.selected?.id == shellID)
        fixture.model.query.language = .sql
        #expect(fixture.model.selectedID == nil)
    }

    @Test func copyingPutsTheDisplayedTextOnThePasteboard() throws {
        let fixture = try Fixture()
        let id = try fixture.add("echo hallo")
        fixture.model.reload()
        fixture.model.select(id)
        fixture.model.copySelected()
        #expect(fixture.pasteboard.string(forType: .string) == "echo hallo")
    }

    @Test func copyingReportsASnippetAndNothingWithoutASelection() throws {
        let fixture = try Fixture()
        let id = try fixture.add("echo hallo")
        fixture.model.reload()
        var copied: [CopiedItem] = []
        fixture.model.onCopied = { copied.append($0) }

        fixture.model.copySelected()
        #expect(copied.isEmpty)

        fixture.model.select(id)
        fixture.model.copySelected()
        #expect(copied == [.snippet])
    }

    @Test func deletingRemovesTheSnippetAndClearsTheSelection() throws {
        let fixture = try Fixture()
        let id = try fixture.add("echo hallo")
        fixture.model.reload()
        fixture.model.select(id)
        fixture.model.deleteSelected()
        #expect(fixture.model.shown.isEmpty)
        #expect(fixture.model.selectedID == nil)
        #expect(try fixture.store.snippet(id: id) == nil)
    }

    @Test func aCommentIsSavedWhenCommittedAndWhenTheSelectionMoves() throws {
        let fixture = try Fixture()
        let first = try fixture.add("echo eins")
        let second = try fixture.add("echo zwei")
        fixture.model.reload()
        fixture.model.select(first)
        fixture.model.commentDraft = "Notiz"
        fixture.model.commitComment()
        #expect(try fixture.store.snippet(id: first)?.comment == "Notiz")
        fixture.model.commentDraft = "Noch eine"
        fixture.model.select(second)
        #expect(try fixture.store.snippet(id: first)?.comment == "Noch eine")
        #expect(fixture.model.commentDraft == "")
    }

    @Test func aSecretInACommentIsNeverStored() throws {
        let fixture = try Fixture()
        let id = try fixture.add("echo hallo")
        fixture.model.reload()
        fixture.model.select(id)
        let token = "ghp_abcdefghijklmnopqrstuvwxyz0123456789"
        fixture.model.commentDraft = "token \(token)"
        fixture.model.commitComment()
        let stored = try fixture.store.snippet(id: id)?.comment
        #expect(stored?.contains(token) != true)
    }

    @Test func creatingSelectsTheNewSnippetAndClearsTheFilters() throws {
        let fixture = try Fixture()
        try fixture.add("ls -la")
        fixture.model.reload()
        fixture.model.query.text = "ls"
        let refusal = fixture.model.create(
            text: "SELECT 1;", language: .sql, comment: "Probe")
        #expect(refusal == nil)
        #expect(fixture.model.query.text == "")
        #expect(fixture.model.selected?.language == .sql)
        #expect(fixture.model.selected?.comment == "Probe")
    }

    @Test func creatingRefusesEmptyTextAndReportsIt() throws {
        let fixture = try Fixture()
        fixture.model.reload()
        #expect(
            fixture.model.create(text: "  ", language: .shell, comment: "") == "Der Text ist leer.")
        #expect(fixture.model.all.isEmpty)
    }

    @Test func creatingTheSameTextAgainJoinsTheExistingSnippet() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la")
        fixture.model.reload()
        #expect(fixture.model.create(text: "ls -la", language: .shell, comment: "") == nil)
        #expect(fixture.model.selectedID == id)
        #expect(fixture.model.notice == "Zu einem bestehenden Snippet hinzugefügt.")
        #expect(fixture.model.all.count == 1)
    }

    @Test func variantsAreOfferedWhenSeveralTextsMerged() throws {
        let fixture = try Fixture()
        let id = try fixture.add("cd /Users/anna/projekt && make")
        fixture.model.reload()
        #expect(
            fixture.model.create(
                text: "cd /Users/ben/projekt && make", language: .shell, comment: "") == nil)
        fixture.model.select(id)
        #expect(fixture.model.variants.count == 2)
        fixture.model.variantIndex = 1
        #expect(fixture.model.displayedText == fixture.model.variants[1].text)
        #expect(!fixture.model.variantTitle(at: 1).isEmpty)
    }

    @Test func committingACommentKeepsTheChosenVariant() throws {
        let fixture = try Fixture()
        let id = try fixture.add("cd /Users/anna/projekt && make")
        _ = fixture.model.create(
            text: "cd /Users/ben/projekt && make", language: .shell, comment: "")
        fixture.model.select(id)
        fixture.model.variantIndex = 1
        fixture.model.commentDraft = "Notiz"
        fixture.model.commitComment()
        #expect(fixture.model.variantIndex == 1)
        #expect(fixture.model.commentDraft == "Notiz")
        #expect(try fixture.store.snippet(id: id)?.comment == "Notiz")
    }

    @Test func aPendingCommentGoesToItsSnippetWhenAFilterHidesIt() throws {
        let fixture = try Fixture()
        let shellID = try fixture.add("ls -la")
        try fixture.add("SELECT 1;", .sql)
        fixture.model.reload()
        fixture.model.select(shellID)
        fixture.model.commentDraft = "bleibt am Shell-Snippet"
        fixture.model.query.language = .sql
        #expect(fixture.model.selectedID == nil)
        #expect(try fixture.store.snippet(id: shellID)?.comment == "bleibt am Shell-Snippet")
    }

    @Test func aPendingCommentIsSavedByAReload() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la")
        fixture.model.reload()
        fixture.model.select(id)
        fixture.model.commentDraft = "vor dem Neuladen"
        fixture.model.reload()
        #expect(try fixture.store.snippet(id: id)?.comment == "vor dem Neuladen")
        #expect(fixture.model.selectedID == id)
    }

    @Test func aPendingCommentGoesToItsSnippetWhenTheSortOrderMovesIt() throws {
        let fixture = try Fixture()
        let first = try fixture.add("alpha --help")
        try fixture.add("zebra --help")
        fixture.model.reload()
        fixture.model.select(first)
        fixture.model.commentDraft = "Notiz"
        fixture.model.setSort(.title, ascending: false)
        #expect(try fixture.store.snippet(id: first)?.comment == "Notiz")
        #expect(fixture.model.selectedID == first)
    }

    @Test func descendingSortReversesTheOrder() throws {
        let fixture = try Fixture()
        try fixture.add("zebra --help")
        try fixture.add("alpha --help")
        fixture.model.reload()
        fixture.model.setSort(.title, ascending: false)
        #expect(
            fixture.model.shown.map { PaletteRow(snippet: $0).title }
                == ["zebra --help", "alpha --help"])
    }

    @Test func theInfoLineLeadsWithTheSyntaxCheck() throws {
        let fixture = try Fixture()
        let valid = try fixture.add("ls -la | grep foo")
        let broken = try fixture.add("echo \"abc")
        fixture.model.reload()
        fixture.model.select(valid)
        #expect(fixture.model.infoLine.hasPrefix("✓ Syntax gültig"))
        fixture.model.select(broken)
        #expect(fixture.model.infoLine.hasPrefix("✗ Syntax ungültig"))
    }

    @Test func syntaxCheckIsSeparateFromTheDetailLine() throws {
        let fixture = try Fixture()
        let broken = try fixture.add("echo \"abc")
        fixture.model.reload()
        fixture.model.select(broken)
        guard case .invalid = fixture.model.syntaxCheck else {
            Issue.record("expected an invalid syntax check")
            return
        }
        #expect(!fixture.model.detailLine.contains("Syntax"))
        #expect(fixture.model.infoLine.hasSuffix(fixture.model.detailLine))
    }

    @Test func topicsAreCountedPerLanguage() throws {
        let fixture = try Fixture()
        try fixture.add("SELECT name FROM users;", .sql)
        try fixture.add("SELECT id FROM users;", .sql)
        try fixture.add("kubectl get pods")
        fixture.model.reload()
        #expect(fixture.model.topics.contains { $0.name.contains("users") && $0.count == 2 })
        fixture.model.query.language = .shell
        #expect(!fixture.model.topics.contains { $0.name.contains("users") })
    }

    @Test func joiningTheSelectedSnippetWithACommentDoesNotLoseItLater() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la")
        fixture.model.reload()
        fixture.model.select(id)
        #expect(fixture.model.create(text: "ls -la", language: .shell, comment: "neu") == nil)
        #expect(fixture.model.commentDraft == "neu")
        fixture.model.commitComment()
        #expect(try fixture.store.snippet(id: id)?.comment == "neu")
    }

    @Test func aReloadKeepsAnEditInProgress() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la")
        fixture.model.reload()
        fixture.model.select(id)
        fixture.model.commentDraft = "halb getippt"
        fixture.model.reload()
        #expect(try fixture.store.snippet(id: id)?.comment == "halb getippt")
        #expect(fixture.model.commentDraft == "halb getippt")
    }

    @Test func aVariantAddedToTheSelectedSnippetShowsWithoutReselecting() throws {
        let fixture = try Fixture()
        let id = try fixture.add("cd /Users/anna/projekt && make")
        fixture.model.reload()
        fixture.model.select(id)
        #expect(fixture.model.variants.isEmpty)
        #expect(
            fixture.model.create(
                text: "cd /Users/ben/projekt && make", language: .shell, comment: "") == nil)
        #expect(fixture.model.selectedID == id)
        #expect(fixture.model.variants.count == 2)
    }

    @Test func sortingByTitleOrdersAscending() throws {
        let fixture = try Fixture()
        try fixture.add("zebra --help")
        try fixture.add("alpha --help")
        fixture.model.reload()
        fixture.model.setSort(.title, ascending: true)
        #expect(
            fixture.model.shown.map { PaletteRow(snippet: $0).title } == [
                "alpha --help", "zebra --help",
            ])
    }

    @Test func theInfoLineNamesLanguageAndOrigin() throws {
        let fixture = try Fixture()
        let id = try fixture.add("echo hallo")
        fixture.model.reload()
        fixture.model.select(id)
        #expect(fixture.model.infoLine.contains("Shell"))
        #expect(fixture.model.infoLine.contains("von Hand hinzugefügt"))
    }

    // MARK: - Editing

    @Test func savingAnEditShowsTheNewTextAndKeepsTheSelection() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la /tmp/a")
        fixture.model.reload()
        fixture.model.select(id)

        #expect(fixture.model.saveEditedText("ls -la /tmp/b") == nil)

        #expect(fixture.model.selectedID == id)
        #expect(fixture.model.displayedText == "ls -la /tmp/b")
    }

    @Test func aRefusedEditSaysWhyAndChangesNothing() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la /tmp/a")
        fixture.model.reload()
        fixture.model.select(id)

        #expect(fixture.model.saveEditedText("   ") == "Der Text ist leer.")
        #expect(fixture.model.displayedText == "ls -la /tmp/a")
    }

    @Test func editingTheChosenVariantLeavesTheOthersAlone() throws {
        let fixture = try Fixture()
        let id = try fixture.add("ls -la /tmp/a")
        // Same structure, so it joins the first snippet as a second variant.
        _ = try SnippetCreator(store: fixture.store).create(
            text: "ls -la /tmp/b", language: .shell, comment: nil)
        fixture.model.reload()
        fixture.model.select(id)
        try #require(fixture.model.variants.count == 2)
        fixture.model.variantIndex = 1
        let kept = fixture.model.variants[0].text

        #expect(fixture.model.saveEditedText("ls -la /tmp/c") == nil)

        #expect(fixture.model.variants.map(\.text).contains(kept))
        #expect(fixture.model.variants.map(\.text).contains("ls -la /tmp/c"))
        #expect(fixture.model.variants.count == 2)
    }
}

extension SnippetsModelTests {
    @Test func theFactsOfTheSelectedSnippetAreLabelled() throws {
        let fixture = try Fixture()
        let id = try fixture.add("kubectl get pods")
        fixture.model.reload()
        fixture.model.select(id)

        let labels = fixture.model.detailFacts.map(\.label)

        #expect(labels.prefix(4) == ["Angelegt", "Zuletzt genutzt", "Häufigkeit", "Herkunft"])
        #expect(fixture.model.detailFacts.allSatisfy { !$0.value.isEmpty })
    }

    @Test func withoutASelectionThereAreNoFacts() throws {
        let fixture = try Fixture()
        #expect(fixture.model.detailFacts.isEmpty)
    }
}
