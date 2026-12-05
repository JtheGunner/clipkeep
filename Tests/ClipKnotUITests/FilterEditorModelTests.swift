import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct FilterEditorModelTests {
    private static func makeModel() throws -> FilterEditorModel {
        try makeModelAndSettings().model
    }

    private static func makeModelAndSettings() throws -> (
        model: FilterEditorModel, settings: SettingsStore
    ) {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("FilterEditorModelTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        let settings = SettingsStore(database: database)
        let model = FilterEditorModel(store: CustomFilterStore(settings: settings))
        model.reload()
        return (model, settings)
    }

    private static let storageKey = "customFilters"

    /// Saves one filter, then rewrites the stored data as a newer build might have left it: with a
    /// step this build does not know. Returns the readable and the unreadable string.
    private func storeUnknownStep(
        _ model: FilterEditorModel, _ settings: SettingsStore
    ) throws -> (readable: String, unreadable: String) {
        fill(model, name: "Alt")
        model.save()
        let readable = try #require(try settings.string(Self.storageKey))
        let unreadable = readable.replacingOccurrences(
            of: "\"uppercase\"", with: "\"stepFromTheFuture\"")
        try #require(unreadable != readable)
        try settings.set(unreadable, for: Self.storageKey)
        return (readable, unreadable)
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

    @Test func savingAfterAFailedLoadKeepsTheStoredFilters() throws {
        let (model, settings) = try Self.makeModelAndSettings()
        let stored = try storeUnknownStep(model, settings)
        model.reload()
        model.startNew()
        fill(model, name: "Neu")
        model.save()
        #expect(try settings.string(Self.storageKey) == stored.unreadable)
        #expect(model.loadFailed)
        #expect(model.library.filters.isEmpty)
        #expect(model.message == nil)
    }

    @Test func importingAfterAFailedLoadKeepsTheStoredFilters() throws {
        let source = try Self.makeModel()
        fill(source, name: "Import")
        source.save()
        let file = try #require(source.exportData())

        let (model, settings) = try Self.makeModelAndSettings()
        let stored = try storeUnknownStep(model, settings)
        model.reload()
        model.importData(file)
        #expect(try settings.string(Self.storageKey) == stored.unreadable)
        #expect(model.loadFailed)
        #expect(model.library.filters.isEmpty)
        #expect(model.message == nil)
    }

    @Test func deletingAfterAFailedLoadKeepsTheStoredFilters() throws {
        let (model, settings) = try Self.makeModelAndSettings()
        fill(model, name: "A")
        model.save()
        let id = try #require(model.library.filters.first?.id)
        model.select(.custom(id))
        try settings.set("kaputt", for: Self.storageKey)
        model.reload()
        #expect(model.loadFailed)
        model.delete()
        #expect(try settings.string(Self.storageKey) == "kaputt")
    }

    @Test func theLoadErrorStaysWhileTheEditorIsUsed() throws {
        let (model, settings) = try Self.makeModelAndSettings()
        try settings.set("kaputt", for: Self.storageKey)
        model.reload()
        model.select(.builtIn(.lowercase))
        #expect(model.loadFailed)
        model.duplicate()
        #expect(model.loadFailed)
        #expect(!model.isReadOnly)
        model.sample = "A"
        #expect(model.preview == "a")
        model.startNew()
        #expect(model.loadFailed)
        #expect(model.exportData() == nil)
        #expect(model.message == nil)
    }

    @Test func aReadableLoadLiftsTheLock() throws {
        let (model, settings) = try Self.makeModelAndSettings()
        #expect(!model.loadFailed)
        let stored = try storeUnknownStep(model, settings)
        model.reload()
        #expect(model.loadFailed)
        #expect(model.message == nil)
        try settings.set(stored.readable, for: Self.storageKey)
        model.reload()
        #expect(!model.loadFailed)
        #expect(model.library.filters.map(\.name) == ["Alt"])
        model.startNew()
        fill(model, name: "Neu")
        model.save()
        #expect(model.message == "Gespeichert.")
        #expect(model.library.filters.map(\.name) == ["Alt", "Neu"])
    }
}
