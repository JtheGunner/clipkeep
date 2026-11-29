import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct NoteEditorModelTests {
    @MainActor private struct Fixture {
        let store: NoteStore
        let note: Note
        let model: NoteEditorModel
        let view: NoteTextView

        init(saveDelay: Duration = .seconds(60)) throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("NoteEditorModelTests-\(UUID().uuidString).db").path
            let database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            store = NoteStore(database: database)
            note = try store.create()
            model = NoteEditorModel(note: note, store: store, saveDelay: saveDelay)
            view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
            view.isRichText = true
            model.textView = view
        }

        func type(_ text: String) {
            view.textStorage?.setAttributedString(
                NSAttributedString(string: text, attributes: NoteTextEditing.baseAttributes))
            model.contentChanged()
        }

        func stored() throws -> Note { try #require(store.all().first { $0.id == note.id }) }
    }

    @Test func aNoteThatWasOnlyViewedIsNeverRewritten() throws {
        let fixture = try Fixture()
        let before = try fixture.stored()
        fixture.model.flush()
        #expect(try fixture.stored() == before)
    }

    @Test func flushWritesTheTextAtOnce() throws {
        let fixture = try Fixture()
        fixture.type("Einkaufen")
        fixture.model.flush()
        let rtf = try fixture.stored().rtf
        #expect(NSAttributedString(rtf: rtf, documentAttributes: nil)?.string == "Einkaufen")
    }

    @Test func editsAreWrittenAfterTheDelay() async throws {
        let fixture = try Fixture(saveDelay: .milliseconds(20))
        fixture.type("später")
        var text: String?
        for _ in 0..<100 where text != "später" {
            try await Task.sleep(for: .milliseconds(50))
            text =
                NSAttributedString(rtf: try fixture.stored().rtf, documentAttributes: nil)?.string
        }
        #expect(text == "später")
    }

    @Test func theFrameIsWrittenWhenItChanged() throws {
        let fixture = try Fixture()
        fixture.model.frameChanged(NoteFrame(x: 40, y: 50, width: 300, height: 240))
        fixture.model.flush()
        let frame = try fixture.stored().frame
        #expect(frame.width == 300)
        #expect(frame.height == 240)
    }

    @Test func settingTheColourSavesItAndTellsTheShell() throws {
        let fixture = try Fixture()
        var repainted = false
        fixture.model.onColorChanged = { repainted = true }
        fixture.model.setColor(.purple)
        #expect(fixture.model.color == .purple)
        #expect(repainted)
        #expect(try fixture.stored().color == .purple)
    }

    @Test func closingHidesTheNoteAndKeepsItsText() throws {
        let fixture = try Fixture()
        fixture.type("bleibt")
        fixture.model.close()
        let stored = try fixture.stored()
        #expect(!stored.isOpen)
        #expect(NSAttributedString(rtf: stored.rtf, documentAttributes: nil)?.string == "bleibt")
    }

    @Test func deletingRemovesTheNoteAndDiscardsPendingEdits() throws {
        let fixture = try Fixture()
        var deleted = false
        fixture.model.onDeleted = { deleted = true }
        fixture.type("weg")
        #expect(fixture.model.delete())
        #expect(deleted)
        #expect(try fixture.store.all().isEmpty)
        fixture.model.flush()
        #expect(try fixture.store.all().isEmpty)
    }

    @Test func anEmptyNoteIsRecognised() throws {
        let fixture = try Fixture()
        #expect(fixture.model.isEmpty)
        fixture.type("  \n ")
        #expect(fixture.model.isEmpty)
        fixture.type("x")
        #expect(!fixture.model.isEmpty)
    }

    @Test func unreadableRTFShowsAnEmptyNoteAndIsNotOverwrittenUntilTyping() throws {
        let fixture = try Fixture()
        try fixture.store.setContent(id: fixture.note.id, rtf: Data("kaputt".utf8))
        let broken = try fixture.stored()
        let model = NoteEditorModel(note: broken, store: fixture.store)
        #expect(model.loadedText().string.isEmpty)
        model.flush()
        #expect(try fixture.stored().rtf == Data("kaputt".utf8))
    }

    @Test func formattingCommandsReachTheTextView() throws {
        let fixture = try Fixture()
        fixture.type("eins")
        fixture.view.setSelectedRange(NSRange(location: 0, length: 4))
        fixture.model.toggleChecklist()
        #expect(fixture.view.string == "☐ eins")
        fixture.model.toggleChecklist()
        fixture.model.toggleBullets()
        #expect(fixture.view.string == "• eins")
        fixture.model.insertTable(sizeIndex: 0)
        #expect(fixture.view.string.contains("\t"))
    }
}
