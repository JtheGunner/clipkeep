import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct TemplatesModelDraftTests {
    @MainActor private struct Fixture {
        let store: TemplateStore
        let model: TemplatesModel
        let first: Int64
        let second: Int64

        init() throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("TemplateDraftTests-\(UUID().uuidString).db").path
            let database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            store = TemplateStore(database: database)
            first = try store.add(name: "A", body: "eins").id
            second = try store.add(name: "B", body: "zwei").id
            model = TemplatesModel(store: store)
            model.reload()
        }

        func edit(_ id: Int64?) {
            model.select(id)
            model.name = "geändert"
            model.body = "ungespeichert"
        }
    }

    @Test func selectingAnotherRowAndReturningKeepsTheDraft() throws {
        let fixture = try Fixture()
        fixture.edit(fixture.first)

        fixture.model.selectFromList(fixture.second)
        #expect(fixture.model.name == "B")
        #expect(fixture.model.body == "zwei")
        fixture.model.selectFromList(fixture.first)

        #expect(fixture.model.name == "geändert")
        #expect(fixture.model.body == "ungespeichert")
        #expect(try fixture.store.get(id: fixture.first)?.body == "eins")
    }

    @Test func selectingTheEditedRowAgainKeepsTheDraft() throws {
        let fixture = try Fixture()
        fixture.edit(fixture.first)
        fixture.model.select(fixture.first)
        #expect(fixture.model.body == "ungespeichert")
    }

    @Test func aNewTemplateKeepsBothDrafts() throws {
        let fixture = try Fixture()
        fixture.edit(fixture.first)

        fixture.model.startNew()
        #expect(fixture.model.name.isEmpty)
        fixture.model.name = "Neu"
        fixture.model.body = "halb"
        fixture.model.select(fixture.first)
        #expect(fixture.model.body == "ungespeichert")
        fixture.model.startNew()

        #expect(fixture.model.name == "Neu")
        #expect(fixture.model.body == "halb")
        #expect(fixture.model.templates.count == 2)
    }

    @Test func onlyADifferingDraftCountsAsUnsaved() throws {
        let fixture = try Fixture()
        fixture.model.select(fixture.first)
        #expect(!fixture.model.hasUnsavedDraft)
        #expect(fixture.model.unsavedDraftCount == 0)

        fixture.model.body = "anders"
        #expect(fixture.model.hasUnsavedDraft)
        #expect(fixture.model.subtitle(of: fixture.first) == "Nicht gespeichert")
        #expect(fixture.model.subtitle(of: fixture.second) == nil)

        fixture.model.select(fixture.second)
        #expect(!fixture.model.hasUnsavedDraft)
        #expect(fixture.model.subtitle(of: fixture.first) == "Nicht gespeichert")
        #expect(fixture.model.unsavedDraftCount == 1)

        fixture.model.select(fixture.first)
        fixture.model.body = "eins"
        #expect(!fixture.model.hasUnsavedDraft)
        #expect(fixture.model.subtitle(of: fixture.first) == nil)
        fixture.model.select(fixture.second)
        #expect(fixture.model.unsavedDraftCount == 0)
    }

    @Test func aNewDraftCountsOnceSomethingIsTyped() throws {
        let fixture = try Fixture()
        #expect(!fixture.model.hasUnsavedDraft)
        fixture.model.name = "N"
        #expect(fixture.model.hasUnsavedDraft)
        fixture.model.select(fixture.first)
        #expect(fixture.model.unsavedDraftCount == 1)
    }

    @Test func discardingGoesBackToTheStoredTemplate() throws {
        let fixture = try Fixture()
        fixture.edit(fixture.first)

        fixture.model.discardDraft()

        #expect(fixture.model.name == "A")
        #expect(fixture.model.body == "eins")
        #expect(!fixture.model.hasUnsavedDraft)
        fixture.model.startNew()
        fixture.model.name = "N"
        fixture.model.discardDraft()
        #expect(fixture.model.name.isEmpty)
        #expect(fixture.model.unsavedDraftCount == 0)
    }

    @Test func savingDropsTheDraft() throws {
        let fixture = try Fixture()
        fixture.edit(fixture.first)
        fixture.model.name = "  mit Rand  "

        fixture.model.save()

        #expect(fixture.model.name == "mit Rand")
        #expect(!fixture.model.hasUnsavedDraft)
        #expect(fixture.model.unsavedDraftCount == 0)
    }

    @Test func savingANewTemplateLeavesTheNextNewOneEmpty() throws {
        let fixture = try Fixture()
        fixture.model.name = "N"
        fixture.model.body = "x"
        fixture.model.save()
        fixture.model.startNew()
        #expect(fixture.model.name.isEmpty)
        #expect(fixture.model.body.isEmpty)
        #expect(fixture.model.unsavedDraftCount == 0)
    }

    @Test func aRefusedSaveKeepsTheDraft() throws {
        let fixture = try Fixture()
        fixture.model.select(fixture.first)
        fixture.model.name = " "
        fixture.model.save()
        fixture.model.select(fixture.second)
        fixture.model.select(fixture.first)
        #expect(fixture.model.name == " ")
        #expect(try fixture.store.get(id: fixture.first)?.name == "A")
    }

    @Test func deletingATemplateDiscardsItsDraft() throws {
        let fixture = try Fixture()
        fixture.edit(fixture.first)
        fixture.model.select(fixture.second)

        fixture.model.delete(id: fixture.first)

        #expect(fixture.model.unsavedDraftCount == 0)
        #expect(fixture.model.editingID == fixture.second)
    }

    @Test func deletingTheEditedTemplateReturnsToTheNewDraft() throws {
        let fixture = try Fixture()
        fixture.model.name = "Neu"
        fixture.edit(fixture.first)

        fixture.model.delete(id: fixture.first)

        #expect(fixture.model.editingID == nil)
        #expect(fixture.model.name == "Neu")
        #expect(fixture.model.unsavedDraftCount == 1)
    }

    @Test(arguments: [true, false])
    func aTemplateDeletedElsewhereTakesItsDraftWithIt(isEdited: Bool) throws {
        let fixture = try Fixture()
        fixture.edit(fixture.first)
        if !isEdited { fixture.model.select(fixture.second) }
        try fixture.store.delete(id: fixture.first)

        fixture.model.reload()

        #expect(fixture.model.unsavedDraftCount == 0)
        #expect(fixture.model.editingID == (isEdited ? nil : fixture.second))
        if isEdited { #expect(fixture.model.name.isEmpty) }
    }
}
