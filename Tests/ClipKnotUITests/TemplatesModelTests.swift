import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct TemplatesModelTests {
    private static func makeStore() throws -> TemplateStore {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("TemplatesModelTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        return TemplateStore(database: database)
    }

    @Test func startsEmptyWithANewDraft() throws {
        let model = TemplatesModel(store: try Self.makeStore())
        model.reload()
        #expect(model.templates.isEmpty)
        #expect(model.editingID == nil)
        #expect(model.name.isEmpty)
        #expect(model.body.isEmpty)
        #expect(model.message == nil)
    }

    @Test func savingANewTemplateAddsAndSelectsIt() throws {
        let model = TemplatesModel(store: try Self.makeStore())
        model.reload()
        model.name = "Gruss"
        model.body = "Hallo {{name}}"
        model.save()
        #expect(model.templates.map(\.name) == ["Gruss"])
        #expect(model.editingID == model.templates.first?.id)
        #expect(model.message == nil)
    }

    @Test func savingAnExistingTemplateUpdatesIt() throws {
        let store = try Self.makeStore()
        let template = try store.add(name: "A", body: "eins")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(template.id)
        #expect(model.name == "A")
        #expect(model.body == "eins")
        model.body = "zwei"
        model.save()
        #expect(try store.get(id: template.id)?.body == "zwei")
        #expect(model.templates.count == 1)
    }

    @Test func selectingNothingStartsANewDraft() throws {
        let store = try Self.makeStore()
        let template = try store.add(name: "A", body: "eins")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(template.id)
        model.select(nil)
        #expect(model.editingID == nil)
        #expect(model.name.isEmpty)
    }

    @Test func invalidInputShowsAGermanMessageAndKeepsTheDraft() throws {
        let model = TemplatesModel(store: try Self.makeStore())
        model.reload()
        model.name = "  "
        model.body = "x"
        model.save()
        #expect(model.message == "Der Name ist leer.")
        model.name = "N"
        model.body = ""
        model.save()
        #expect(model.message == "Der Text ist leer.")
        #expect(model.name == "N")
        #expect(model.templates.isEmpty)
    }

    @Test func tooLongInputIsReported() throws {
        let model = TemplatesModel(store: try Self.makeStore())
        model.reload()
        model.name = String(repeating: "n", count: TemplateStore.maximumNameLength + 1)
        model.body = "x"
        model.save()
        #expect(model.message == "Der Name ist zu lang.")
        model.name = "N"
        model.body = String(repeating: "x", count: TemplateStore.maximumBodyLength + 1)
        model.save()
        #expect(model.message == "Der Text ist zu lang.")
    }

    @Test func deletingRemovesTheTemplateAndStartsANewDraft() throws {
        let store = try Self.makeStore()
        let template = try store.add(name: "A", body: "eins")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(template.id)
        model.delete(id: template.id)
        #expect(model.templates.isEmpty)
        #expect(try store.get(id: template.id) == nil)
        #expect(model.editingID == nil)
        #expect(model.name.isEmpty)
    }

    @Test func deletingAnotherRowKeepsTheUnsavedEditsOfTheSelectedOne() throws {
        let store = try Self.makeStore()
        let selected = try store.add(name: "A", body: "eins")
        let other = try store.add(name: "B", body: "zwei")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(selected.id)
        model.name = "A neu"
        model.body = "ungespeichert"
        model.delete(id: other.id)
        #expect(model.templates.map(\.id) == [selected.id])
        #expect(model.editingID == selected.id)
        #expect(model.name == "A neu")
        #expect(model.body == "ungespeichert")
        #expect(try store.get(id: other.id) == nil)
    }

    @Test func deletingAnUnknownTemplateKeepsTheDraftAndDoesNotFail() throws {
        let model = TemplatesModel(store: try Self.makeStore())
        model.reload()
        model.name = "Entwurf"
        model.body = "Text"
        model.delete(id: 9999)
        #expect(model.name == "Entwurf")
        #expect(model.body == "Text")
    }

    @Test func savingATemplateDeletedElsewhereReportsItAndKeepsTheDraft() throws {
        let store = try Self.makeStore()
        let template = try store.add(name: "A", body: "eins")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(template.id)
        try store.delete(id: template.id)
        model.body = "zwei"
        model.save()
        #expect(model.message == "Das Template existiert nicht mehr.")
        #expect(model.body == "zwei")
    }

    @Test func reloadKeepsTheSelectionAndDropsAVanishedOne() throws {
        let store = try Self.makeStore()
        let template = try store.add(name: "A", body: "eins")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(template.id)
        model.reload()
        #expect(model.editingID == template.id)
        try store.delete(id: template.id)
        model.reload()
        #expect(model.editingID == nil)
        #expect(model.name.isEmpty)
    }

    @Test func newTemplateClearsTheMessage() throws {
        let model = TemplatesModel(store: try Self.makeStore())
        model.reload()
        model.save()
        #expect(model.message != nil)
        model.startNew()
        #expect(model.message == nil)
    }
}

// MARK: - Search

extension TemplatesModelTests {
    @Test func searchMatchesNameAndBodyCaseInsensitively() throws {
        let store = try Self.makeStore()
        try store.add(name: "Gruss", body: "Hallo Welt")
        try store.add(name: "Absage", body: "Leider nein")
        let model = TemplatesModel(store: store)
        model.reload()
        model.searchText = "GRUSS"
        #expect(model.visibleTemplates.map(\.name) == ["Gruss"])
        model.searchText = "leider"
        #expect(model.visibleTemplates.map(\.name) == ["Absage"])
        model.searchText = "absage nein"
        #expect(model.visibleTemplates.map(\.name) == ["Absage"])
        model.searchText = " "
        #expect(model.visibleTemplates.count == 2)
        model.searchText = "zzz"
        #expect(model.visibleTemplates.isEmpty)
        #expect(model.templates.count == 2)
    }

    @Test func anUnsavedDraftSurvivesAHiddenSelectionAndAClearedBinding() throws {
        let store = try Self.makeStore()
        let template = try store.add(name: "Gruss", body: "Hallo")
        try store.add(name: "Absage", body: "Nein")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(template.id)
        model.body = "Hallo, ungespeichert"
        model.searchText = "absage"
        model.selectFromList(nil)
        #expect(model.editingID == template.id)
        #expect(model.body == "Hallo, ungespeichert")
        model.searchText = ""
        #expect(model.editingVisibleTemplate?.id == template.id)
    }

    @Test func aNewDraftSurvivesFilteringToo() throws {
        let store = try Self.makeStore()
        try store.add(name: "Gruss", body: "Hallo")
        let model = TemplatesModel(store: store)
        model.reload()
        model.name = "Entwurf"
        model.searchText = "gruss"
        model.selectFromList(nil)
        #expect(model.name == "Entwurf")
    }

    @Test func selectingAnotherVisibleRowWorksWhileFiltering() throws {
        let store = try Self.makeStore()
        let first = try store.add(name: "Gruss", body: "Hallo")
        let second = try store.add(name: "Absage", body: "Nein")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(first.id)
        model.searchText = "absage"
        model.selectFromList(second.id)
        #expect(model.editingID == second.id)
        #expect(model.name == "Absage")
    }

    @Test func savingANewTemplateClearsTheSearchAndSelectsIt() throws {
        let store = try Self.makeStore()
        try store.add(name: "Gruss", body: "Hallo")
        let model = TemplatesModel(store: store)
        model.reload()
        model.searchText = "gruss"
        model.name = "Neu"
        model.body = "Text"
        model.save()
        #expect(model.searchText.isEmpty)
        #expect(model.editingVisibleTemplate?.name == "Neu")
    }

    @Test func savingAnExistingTemplateKeepsTheSearch() throws {
        let store = try Self.makeStore()
        let template = try store.add(name: "Gruss", body: "Hallo")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(template.id)
        model.searchText = "gruss"
        model.save()
        #expect(model.searchText == "gruss")
    }

    @Test func reloadKeepsTheSearch() throws {
        let store = try Self.makeStore()
        try store.add(name: "Gruss", body: "Hallo")
        let model = TemplatesModel(store: store)
        model.reload()
        model.searchText = "gruss"
        model.reload()
        #expect(model.searchText == "gruss")
        #expect(model.visibleTemplates.count == 1)
    }

    @Test func aHiddenTemplateIsNotOfferedForDeletion() throws {
        let store = try Self.makeStore()
        let template = try store.add(name: "Gruss", body: "Hallo")
        try store.add(name: "Absage", body: "Nein")
        let model = TemplatesModel(store: store)
        model.reload()
        model.select(template.id)
        #expect(model.editingVisibleTemplate?.id == template.id)
        model.searchText = "absage"
        #expect(model.editingVisibleTemplate == nil)
    }
}
