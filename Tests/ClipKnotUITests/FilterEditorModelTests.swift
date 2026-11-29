import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct FilterEditorModelTests {
    private static func makeModel() throws -> FilterEditorModel {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("FilterEditorModelTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        let model = FilterEditorModel(
            store: CustomFilterStore(settings: SettingsStore(database: database)))
        model.reload()
        return model
    }

    private func fill(_ model: FilterEditorModel, name: String, shortcut: String = "") {
        model.name = name
        model.shortcut = shortcut
        model.steps = [
            FilterStepDraft(kind: TextFilter.uppercase.rawValue),
            FilterStepDraft(kind: FilterStepDraft.suffixKind, first: "!"),
        ]
    }

    @Test func previewRunsTheStepsOnTheSample() throws {
        let model = try Self.makeModel()
        fill(model, name: "Laut")
        model.sample = "hi"
        #expect(model.preview == "HI!")
        model.addStep()
        model.steps[2].kind = FilterStepDraft.prefixKind
        model.steps[2].first = ">"
        #expect(model.preview == ">HI!")
    }

    @Test func anExpandingChainShowsTheHintInsteadOfAPreview() throws {
        let model = try Self.makeModel()
        model.sample = "a"
        model.steps = Array(
            repeating: FilterStepDraft(
                kind: FilterStepDraft.replaceKind, first: "a",
                second: String(repeating: "a", count: 1_000)),
            count: 5)
        #expect(model.previewError == "Ergebnis zu gross")
        #expect(model.preview.isEmpty)
        #expect(model.sample == "a")
        model.steps = [FilterStepDraft(kind: TextFilter.uppercase.rawValue)]
        #expect(model.previewError == nil)
        #expect(model.preview == "A")
    }

    @Test func aHugeSampleIsCutForThePreviewButKept() throws {
        let model = try Self.makeModel()
        let limit = FilterEditorModel.maximumPreviewCharacters
        model.sample = String(repeating: "a", count: limit + 500)
        model.steps = [FilterStepDraft(kind: TextFilter.uppercase.rawValue)]
        let result = model.previewResult
        #expect(result.isTruncated)
        #expect(result.error == nil)
        #expect(result.text.count == limit)
        #expect(model.sample.count == limit + 500)
        model.sample = "kurz"
        #expect(!model.previewResult.isTruncated)
    }

    @Test func stepsCanBeReordered() throws {
        let model = try Self.makeModel()
        fill(model, name: "X")
        model.sample = "a"
        model.moveStep(id: model.steps[1].id, by: -1)
        #expect(model.preview == "A!")
        #expect(model.steps.map(\.kind) == [FilterStepDraft.suffixKind, "uppercase"])
        model.moveStep(id: model.steps[0].id, by: -1)
        #expect(model.steps.count == 2)
    }

    @Test func savingAddsAndSelectsTheFilter() throws {
        let model = try Self.makeModel()
        fill(model, name: " Laut ", shortcut: "LL")
        model.save()
        #expect(model.message == "Gespeichert.")
        #expect(!model.messageIsError)
        #expect(model.library.filters.map(\.name) == ["Laut"])
        #expect(model.shortcut == "ll")
        #expect(model.canDelete)
        #expect(model.sections.map(\.name) == ["Eingebaut", "Eigene"])
    }

    @Test func aTakenShortcutIsShownWhileTypingAndRefusedOnSave() throws {
        let model = try Self.makeModel()
        fill(model, name: "Erster", shortcut: "aa")
        model.save()
        model.startNew()
        fill(model, name: "Zweiter", shortcut: "AA")
        #expect(model.shortcutConflict == "Das Kürzel «aa» gehört schon zu «Erster».")
        model.save()
        #expect(model.messageIsError)
        #expect(model.library.filters.count == 1)
        model.shortcut = "uppercase"
        #expect(model.shortcutConflict?.contains(TextFilter.uppercase.title) == true)
        model.shortcut = "a b"
        #expect(model.shortcutConflict?.contains("einem Wort") == true)
    }

    @Test func invalidFiltersShowTheProblemAndKeepTheInput() throws {
        let model = try Self.makeModel()
        fill(model, name: "")
        model.save()
        #expect(model.message == "Der Name ist leer.")
        model.name = "N"
        model.steps = []
        model.save()
        #expect(model.message == "Der Filter braucht mindestens einen Schritt.")
        #expect(model.library.filters.isEmpty)
    }

    @Test func builtInFiltersAreReadOnlyButCanBeCopied() throws {
        let model = try Self.makeModel()
        model.select(.builtIn(.lowercase))
        #expect(model.isReadOnly)
        #expect(model.steps.map(\.kind) == ["lowercase"])
        model.save()
        #expect(model.library.filters.isEmpty)
        model.duplicate()
        #expect(!model.isReadOnly)
        #expect(model.name == TextFilter.lowercase.title + " (Kopie)")
        #expect(model.steps.map(\.kind) == ["lowercase"])
    }

    @Test func searchFindsByNameAndShortcutAcrossGroups() throws {
        let model = try Self.makeModel()
        fill(model, name: "Mein Zitat", shortcut: "zz")
        model.save()
        model.search = "zitat"
        #expect(model.sections.map(\.name) == ["Eigene"])
        model.search = "ZZ"
        #expect(model.sections.map(\.name) == ["Eigene"])
        model.search = "klein"
        #expect(model.sections.map(\.name) == ["Eingebaut"])
        model.search = "gibtesnicht"
        #expect(model.sections.isEmpty)
    }

    @Test func deletingRemovesTheFilterAndFreesTheShortcut() throws {
        let model = try Self.makeModel()
        fill(model, name: "A", shortcut: "kk")
        model.save()
        model.delete()
        #expect(model.library.filters.isEmpty)
        #expect(model.selection == nil)
        fill(model, name: "B", shortcut: "kk")
        #expect(model.shortcutConflict == nil)
    }

    @Test func exportAndImportThroughTheModel() throws {
        let source = try Self.makeModel()
        #expect(source.exportData() == nil)
        #expect(source.messageIsError)
        fill(source, name: "A", shortcut: "kk")
        source.save()
        let data = try #require(source.exportData())

        let target = try Self.makeModel()
        target.importData(data)
        #expect(target.message == "1 Filter importiert.")
        #expect(target.library.filters.map(\.name) == ["A"])
    }

    @Test func aBadFileIsRejectedWithAMessageAndAddsNothing() throws {
        let model = try Self.makeModel()
        model.importData(Data("nope".utf8))
        #expect(model.message == "Import abgewiesen: Die Datei ist kein JSON.")
        model.importData(Data("{\"format\":\"x\"}".utf8))
        #expect(model.message == "Import abgewiesen: Das ist keine Filter-Datei von ClipKnot.")
        #expect(model.messageIsError)
        #expect(model.library.filters.isEmpty)
    }

    @Test func filtersSurviveReload() throws {
        let model = try Self.makeModel()
        fill(model, name: "A")
        model.save()
        model.reload()
        #expect(model.library.filters.map(\.name) == ["A"])
    }
}
