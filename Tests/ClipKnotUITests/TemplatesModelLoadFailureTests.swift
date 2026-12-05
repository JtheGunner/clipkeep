import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

/// A failed read of the templates says nothing about what is stored.
@MainActor
@Suite struct TemplatesModelLoadFailureTests {
    @MainActor private final class Fixture {
        let store: TemplateStore
        private(set) var model: TemplatesModel!
        let first: Int64
        var readsFail = false

        struct ReadFailure: Error {}

        init() throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("TemplateFailureTests-\(UUID().uuidString).db").path
            let database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            let store = TemplateStore(database: database)
            self.store = store
            first = try store.add(name: "A", body: "eins").id
            model = TemplatesModel(store: store) { [unowned self] in
                if readsFail { throw ReadFailure() }
                return try store.list()
            }
            model.reload()
            model.select(first)
        }
    }

    @Test func anUnchangedEditorStaysSavedWhenTheReadFails() throws {
        let fixture = try Fixture()
        fixture.readsFail = true

        fixture.model.reload()

        #expect(fixture.model.message == "Die Templates konnten nicht geladen werden.")
        #expect(fixture.model.templates.map(\.id) == [fixture.first])
        #expect(!fixture.model.hasUnsavedDraft)
        #expect(fixture.model.unsavedDraftCount == 0)
        #expect(fixture.model.subtitle(of: fixture.first) == nil)
        fixture.model.discardDraft()
        #expect(fixture.model.body == "eins")
        fixture.model.startNew()
        #expect(fixture.model.unsavedDraftCount == 0)
    }

    @Test func savingStaysSavedWhenTheReadAfterItFails() throws {
        let fixture = try Fixture()
        fixture.readsFail = true
        fixture.model.body = "zwei"

        fixture.model.save()

        #expect(!fixture.model.hasUnsavedDraft)
        fixture.model.startNew()
        fixture.model.name = "B"
        fixture.model.body = "neu"
        fixture.model.save()
        #expect(!fixture.model.hasUnsavedDraft)
        #expect(fixture.model.unsavedDraftCount == 0)
        #expect(fixture.model.templates.map(\.body) == ["zwei", "neu"])
    }

    @Test func aDeletedTemplateIsGoneWhenTheReadAfterItFails() throws {
        let fixture = try Fixture()
        fixture.readsFail = true

        fixture.model.delete(id: fixture.first)

        #expect(fixture.model.templates.isEmpty)
        #expect(fixture.model.editingID == nil)
        #expect(fixture.model.unsavedDraftCount == 0)
    }
}
