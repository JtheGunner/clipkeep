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
        #expect(!model.canDelete)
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
        #expect(model.canDelete)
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
        #expect(!model.canDelete)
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
        model.delete()
        #expect(model.templates.isEmpty)
        #expect(try store.get(id: template.id) == nil)
        #expect(model.editingID == nil)
        #expect(model.name.isEmpty)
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
