import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor private struct Fixture {
    let database: Database
    let snippets: SnippetsModel
    let templates: TemplatesModel
    let notes: NotesAreaModel
    let noteStore: NoteStore

    init() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("UnsavedWorkTests-\(UUID().uuidString).db").path
        database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        let snippetStore = SnippetStore(database: database)
        // An anonymiser that lets the value through makes the comment refused.
        let lenient = SnippetAnonymizer(
            detector: SecretDetector(allowedHashes: [ContentHashing.exactHash("hunter2hunter2")]))
        snippets = SnippetsModel(
            store: snippetStore,
            creator: SnippetCreator(store: snippetStore, anonymizer: lenient))
        templates = TemplatesModel(store: TemplateStore(database: database))
        noteStore = NoteStore(database: database)
        notes = NotesAreaModel(store: noteStore)
        _ = try SnippetCreator(store: snippetStore).create(
            text: "ls -la", language: .shell, comment: nil)
        snippets.reload()
        snippets.select(snippets.shown.first?.id)
        templates.reload()
        let note = try noteStore.create()
        try noteStore.setOpen(id: note.id, false)
        notes.reload()
        notes.select(note.id)
    }

    func type(_ text: String, into editor: NoteEditorModel) -> NoteTextView {
        let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        view.isRichText = true
        view.textStorage?.setAttributedString(
            NSAttributedString(string: text, attributes: NoteTextEditing.baseAttributes))
        editor.textView = view
        editor.contentChanged()
        return view
    }

    func saveBeforeQuit(noteWindows: [NoteEditorModel] = []) -> UnsavedWork {
        UnsavedWork.afterSaving(
            snippets: snippets, templates: templates, notes: notes, noteWindows: noteWindows)
    }
}

@MainActor
@Suite struct UnsavedWorkTests {
    @Test func nothingUnsavedAsksNothing() throws {
        let fixture = try Fixture()
        #expect(fixture.saveBeforeQuit().summary == nil)
    }

    @Test func whatCanBeSavedIsSavedAndNotAskedAbout() throws {
        let fixture = try Fixture()
        fixture.snippets.commentDraft = "noch im Feld"
        let editor = try #require(fixture.notes.editor)
        let view = fixture.type("noch nicht geschrieben", into: editor)
        let windowNote = try fixture.noteStore.create()
        let window = NoteEditorModel(note: windowNote, store: fixture.noteStore)
        let windowView = fixture.type("im Fenster", into: window)

        let unsaved = fixture.saveBeforeQuit(noteWindows: [window])

        #expect(unsaved.summary == nil)
        #expect(fixture.snippets.selected?.comment == "noch im Feld")
        #expect(
            try fixture.noteStore.all().map(NotesAreaModel.plainText(of:)) == [
                "noch nicht geschrieben", "im Fenster",
            ])
        withExtendedLifetime((view, windowView)) {}
    }

    @Test func everythingThatCannotBeSavedIsCounted() throws {
        let fixture = try Fixture()
        fixture.snippets.commentDraft = "DB_PASSWORD=hunter2hunter2"
        fixture.templates.name = "Entwurf"
        let tooLarge = String(repeating: "x", count: NoteStore.maximumRTFBytes + 1)
        let editor = try #require(fixture.notes.editor)
        let view = fixture.type(tooLarge, into: editor)
        let window = NoteEditorModel(note: try fixture.noteStore.create(), store: fixture.noteStore)
        let windowView = fixture.type(tooLarge, into: window)

        let unsaved = fixture.saveBeforeQuit(noteWindows: [window])

        #expect(unsaved == UnsavedWork(comments: 1, templates: 1, notes: 2))
        #expect(unsaved.summary == "1 Snippet-Kommentar, 1 Template, 2 Notizen")
        #expect(fixture.snippets.selected?.comment == nil)
        withExtendedLifetime((view, windowView)) {}
    }

    @Test func aHeldCommentOfASnippetDeletedElsewhereIsNotCounted() throws {
        let fixture = try Fixture()
        fixture.snippets.commentDraft = "DB_PASSWORD=hunter2hunter2"
        let id = try #require(fixture.snippets.selectedID)
        fixture.snippets.select(nil)
        _ = try SnippetStore(database: fixture.database).delete(id: id)

        #expect(fixture.saveBeforeQuit().summary == nil)
    }

    @Test func theSummaryNamesOnlyWhatIsUnsaved() {
        #expect(
            UnsavedWork(comments: 2, templates: 0, notes: 1).summary
                == "2 Snippet-Kommentare, 1 Notiz")
        #expect(UnsavedWork(comments: 0, templates: 3, notes: 0).summary == "3 Templates")
    }

    @Test func beforeTheDatabaseIsOpenOnlyTheNoteWindowsCount() throws {
        let fixture = try Fixture()
        let services = AppServicesModel()
        #expect(services.saveBeforeQuit(noteWindows: []).summary == nil)
        let window = NoteEditorModel(note: try fixture.noteStore.create(), store: fixture.noteStore)
        let view = fixture.type("im Fenster", into: window)

        #expect(services.saveBeforeQuit(noteWindows: [window]).summary == nil)

        #expect(try fixture.noteStore.all().map(NotesAreaModel.plainText(of:)).last == "im Fenster")
        withExtendedLifetime(view) {}
    }

    @Test func theOpenAreasAreAskedOnceTheDatabaseIsOpen() throws {
        let fixture = try Fixture()
        let services = AppServicesModel()
        let areas = AppServices(database: fixture.database)
        services.markReady(areas)
        areas.templates.body = "Entwurf"

        #expect(services.saveBeforeQuit(noteWindows: []).summary == "1 Template")
    }
}
