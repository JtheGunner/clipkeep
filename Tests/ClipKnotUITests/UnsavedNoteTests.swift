import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

private let tooLargeText = String(repeating: "x", count: NoteStore.maximumRTFBytes + 1)
private let tooLarge =
    "Die Notiz ist zu gross und wird nicht gespeichert. Kürze den Text, dann wird er gespeichert."
private let notSaved = "Die Notiz konnte nicht gespeichert werden. Der Text bleibt erhalten."
private let noWindow = " Als Fenster lässt sie sich erst danach öffnen."

@MainActor private struct Fixture {
    let store: NoteStore
    let model: NotesAreaModel
    let first: Int64
    let second: Int64
    let pasteboard: NSPasteboard

    init() throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("UnsavedNoteTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        store = NoteStore(database: database)
        first = try store.create().id
        second = try store.create().id
        try store.setOpen(id: first, false)
        try store.setOpen(id: second, false)
        pasteboard = NSPasteboard(name: NSPasteboard.Name("unsaved-note-\(UUID().uuidString)"))
        model = NotesAreaModel(store: store, copyWriter: OwnCopyWriter(pasteboard: pasteboard))
        model.reload()
        model.select(first)
    }

    /// Types into the editor of the selected note, as its text view would.
    @discardableResult
    func type(_ text: String) throws -> NoteTextView {
        let editor = try #require(model.editor)
        return Self.type(text, into: editor)
    }

    @discardableResult
    static func type(_ text: String, into editor: NoteEditorModel) -> NoteTextView {
        let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        view.isRichText = true
        view.textStorage?.setAttributedString(
            NSAttributedString(string: text, attributes: NoteTextEditing.baseAttributes))
        editor.textView = view
        editor.contentChanged()
        return view
    }

    func storedText(of id: Int64) throws -> String {
        let note = try #require(store.all().first { $0.id == id })
        return NotesAreaModel.plainText(of: note)
    }
}

@MainActor
@Suite struct UnsavedNoteTests {
    @Test func aTooLargeNoteSaysSoAndKeepsItsText() throws {
        let fixture = try Fixture()
        let view = try fixture.type(tooLargeText)
        let editor = try #require(fixture.model.editor)

        editor.flush()

        #expect(editor.saveProblem == tooLarge)
        #expect(editor.hasUnsavedText)
        #expect(editor.loadedText().string == tooLargeText)
        #expect(try fixture.storedText(of: fixture.first) == "")
        withExtendedLifetime(view) {}
    }

    @Test func aShortenedNoteIsSavedAndTheMessageGoes() throws {
        let fixture = try Fixture()
        try fixture.type(tooLargeText)
        let editor = try #require(fixture.model.editor)
        editor.flush()

        let view = try fixture.type("kurz")
        editor.flush()

        #expect(editor.saveProblem == nil)
        #expect(!editor.hasUnsavedText)
        #expect(try fixture.storedText(of: fixture.first) == "kurz")
        #expect(fixture.model.unsavedNoteCount == 0)
        withExtendedLifetime(view) {}
    }

    @Test func anyOtherSaveErrorShowsAMessageToo() throws {
        let fixture = try Fixture()
        let view = try fixture.type("Entwurf")
        let editor = try #require(fixture.model.editor)
        try fixture.store.delete(id: fixture.first)

        editor.flush()

        #expect(editor.saveProblem == notSaved)
        #expect(editor.loadedText().string == "Entwurf")
        withExtendedLifetime(view) {}
    }

    @Test func textStaysWhenTheTextViewGoesAwayBeforeItWasSaved() throws {
        let fixture = try Fixture()
        let editor = try #require(fixture.model.editor)
        let view = try fixture.type("noch offen")

        editor.textViewWillGoAway(view)
        editor.textView = nil
        editor.flush()

        #expect(try fixture.storedText(of: fixture.first) == "noch offen")
    }

    @Test func unsavableTextSurvivesAnotherRow() throws {
        let fixture = try Fixture()
        try fixture.type(tooLargeText)

        fixture.model.select(fixture.second)
        #expect(fixture.model.editor?.note.id == fixture.second)
        #expect(fixture.model.editor?.saveProblem == nil)
        #expect(fixture.model.unsavedNoteCount == 1)
        fixture.model.reload()
        fixture.model.select(fixture.first)

        let editor = try #require(fixture.model.editor)
        #expect(editor.loadedText().string == tooLargeText)
        #expect(editor.saveProblem == tooLarge)
        #expect(fixture.model.unsavedNoteCount == 1)
    }

    @Test func unsavableTextSurvivesANewNoteAndCanBeCopied() throws {
        let fixture = try Fixture()
        try fixture.type(tooLargeText)

        fixture.model.createNote()

        #expect(fixture.model.selectedID != fixture.first)
        #expect(fixture.model.unsavedNoteCount == 1)
        #expect(fixture.model.copyNote(fixture.first))
        #expect(fixture.pasteboard.string(forType: .string) == tooLargeText)
        fixture.model.flush()
        #expect(fixture.model.unsavedNoteCount == 1)
        #expect(try fixture.storedText(of: fixture.first) == "")
    }

    @Test func aRestoredNoteIsSavedOnceShortened() throws {
        let fixture = try Fixture()
        try fixture.type(tooLargeText)
        fixture.model.select(fixture.second)
        fixture.model.select(fixture.first)

        let view = try fixture.type("gekürzt")
        fixture.model.select(fixture.second)

        #expect(fixture.model.unsavedNoteCount == 0)
        #expect(try fixture.storedText(of: fixture.first) == "gekürzt")
        withExtendedLifetime(view) {}
    }

    @Test func detachingUnsavableTextIsRefused() throws {
        let fixture = try Fixture()
        var opened: [Int64] = []
        fixture.model.detachPanel = { opened.append($0) }
        try fixture.type(tooLargeText)

        fixture.model.detachSelectedAsPanel()
        fixture.model.detachSelectedAsPanel()

        #expect(opened.isEmpty)
        #expect(fixture.model.editor?.saveProblem == tooLarge + noWindow)
        fixture.model.select(fixture.second)
        fixture.model.performRowAction(for: fixture.first)
        #expect(opened.isEmpty)
        #expect(fixture.model.selectedID == fixture.first)
        #expect(fixture.model.editor?.saveProblem == tooLarge + noWindow)
    }

    @Test func deletingTheNoteDropsItsText() throws {
        let fixture = try Fixture()
        try fixture.type(tooLargeText)
        fixture.model.editor?.flush()

        #expect(fixture.model.editor?.delete() == true)

        #expect(fixture.model.unsavedNoteCount == 0)
    }

    @Test func aNoteDeletedElsewhereDropsItsText() throws {
        let fixture = try Fixture()
        try fixture.type(tooLargeText)
        fixture.model.select(fixture.second)
        try fixture.store.delete(id: fixture.first)

        fixture.model.reload()

        #expect(fixture.model.unsavedNoteCount == 0)
    }

    @Test func closingASavableNoteAsksNothing() throws {
        let fixture = try Fixture()
        let view = try fixture.type("passt")
        let editor = try #require(fixture.model.editor)

        #expect(!editor.flushAndCheckForLoss())

        #expect(try fixture.storedText(of: fixture.first) == "passt")
        withExtendedLifetime(view) {}
    }

    @Test func closingUnsavableTextAsksAndDiscardingKeepsTheStoredText() throws {
        let fixture = try Fixture()
        let editor = try #require(fixture.model.editor)
        let saved = try fixture.type("gespeichert")
        editor.flush()
        let view = try fixture.type(tooLargeText)

        #expect(editor.flushAndCheckForLoss())
        editor.discardUnsavedText()
        editor.close()

        #expect(editor.saveProblem == nil)
        #expect(!editor.hasUnsavedText)
        #expect(try fixture.storedText(of: fixture.first) == "gespeichert")
        withExtendedLifetime((saved, view)) {}
    }
}
