import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct NotesAreaModelTests {
    @MainActor private struct Fixture {
        let store: NoteStore
        let model: NotesAreaModel
        let pasteboard: NSPasteboard

        init() throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("NotesAreaModelTests-\(UUID().uuidString).db").path
            let database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            store = NoteStore(database: database)
            pasteboard = NSPasteboard(name: NSPasteboard.Name("notes-test-\(UUID().uuidString)"))
            model = NotesAreaModel(store: store, copyWriter: OwnCopyWriter(pasteboard: pasteboard))
        }

        @discardableResult
        func add(_ text: String, isOpen: Bool = false, created: Date = Date()) throws -> Note {
            let rtf = try NSAttributedString(string: text).data(
                from: NSRange(location: 0, length: (text as NSString).length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            let note = try store.create(rtf: rtf, now: created)
            if !isOpen { try store.setOpen(id: note.id, false) }
            return note
        }
    }

    @Test func listsEveryStoredNoteHiddenOnesIncluded() throws {
        let fixture = try Fixture()
        try fixture.add("offen", isOpen: true)
        try fixture.add("versteckt")
        fixture.model.reload()
        #expect(fixture.model.notes.count == 2)
    }

    @Test func theTextOfANoteIsItsWholePlainText() throws {
        let fixture = try Fixture()
        let note = try fixture.add("Einkaufsliste\n  Milch")
        fixture.model.reload()
        #expect(fixture.model.text(of: note.id) == "Einkaufsliste\n  Milch")
        #expect(fixture.model.text(of: note.id + 1) == "")
    }

    @Test func titlesUseTheFirstLine() throws {
        let fixture = try Fixture()
        let note = try fixture.add("\n  Einkaufsliste \nMilch")
        #expect(NotesAreaModel.title(of: note) == "Einkaufsliste")
        #expect(NotesAreaModel.title(of: try fixture.store.create()) == "Leere Notiz")
        let long = try fixture.add(String(repeating: "x", count: 100))
        #expect(NotesAreaModel.title(of: long).count == 60)
    }

    @Test func deletingAfterSelectingAnotherRowRemovesOnlyThatNote() throws {
        let fixture = try Fixture()
        let first = try fixture.add("eins")
        let second = try fixture.add("zwei")
        fixture.model.reload()
        fixture.model.select(first.id)
        // A context menu on the second row selects it first, then deletes the shown note.
        fixture.model.select(second.id)
        #expect(fixture.model.editor?.delete() == true)
        #expect(fixture.model.notes.map(\.id) == [first.id])
        #expect(fixture.model.selectedID == nil)
    }

    @Test func requestingDeletionAsksForANoteWithText() throws {
        let fixture = try Fixture()
        let note = try fixture.add("eins")
        fixture.model.reload()
        fixture.model.select(note.id)
        // No text view is attached here: the stored text decides, not an empty editor.
        #expect(fixture.model.requestDeletionOfSelected() == .needsConfirmation)
        #expect(fixture.model.notes.count == 1)
    }

    @Test func requestingDeletionRemovesAnEmptyNoteAtOnce() throws {
        let fixture = try Fixture()
        let note = try fixture.add(" \n\t ")
        let kept = try fixture.add("bleibt")
        fixture.model.reload()
        fixture.model.select(note.id)
        #expect(fixture.model.requestDeletionOfSelected() == .deleted)
        #expect(fixture.model.notes.map(\.id) == [kept.id])
        #expect(fixture.model.selectedID == nil)
        // A held key finds nothing selected.
        #expect(fixture.model.requestDeletionOfSelected() == .nothing)
        #expect(fixture.model.notes.count == 1)
    }

    @Test func requestingDeletionAsksForTextThatIsNotSavedYet() throws {
        let fixture = try Fixture()
        let note = try fixture.add("")
        fixture.model.reload()
        fixture.model.select(note.id)
        let textView = NSTextView()
        textView.string = "gerade getippt"
        fixture.model.editor?.textView = textView

        #expect(fixture.model.requestDeletionOfSelected() == .needsConfirmation)

        let stored = try fixture.store.all()
        #expect(stored.map(\.id) == [note.id])
        // Nothing was flushed: only the text view knows the text.
        #expect(stored.map(NotesAreaModel.plainText(of:)) == [""])
    }

    /// Both read as no text at all, yet there is something stored that would be lost.
    @Test(arguments: [
        "kaputt",
        #"{\rtf1\ansi{\pict\pngblip 89504e470d0a1a0a}}"#,
        #"{\rtf1\ansi{\object\objemb{\*\objdata 0105000002000000}}}"#,
        #"{\rtf1\ansi{{\NeXTGraphic a.png \width20 \height20}\'ac}}"#,
    ])
    func requestingDeletionAsksForStoredContentThatShowsNoText(rtf: String) throws {
        let fixture = try Fixture()
        let note = try fixture.store.create(rtf: Data(rtf.utf8))
        try fixture.store.setOpen(id: note.id, false)
        fixture.model.reload()
        fixture.model.select(note.id)
        #expect(fixture.model.editor?.currentText == "")

        #expect(fixture.model.requestDeletionOfSelected() == .needsConfirmation)

        #expect(try fixture.store.all().map(\.id) == [note.id])
    }

    @Test func requestingDeletionDoesNothingWithoutASelection() throws {
        let fixture = try Fixture()
        try fixture.add("")
        fixture.model.reload()
        #expect(fixture.model.requestDeletionOfSelected() == .nothing)
        #expect(fixture.model.notes.count == 1)
    }

    @Test func requestingDeletionLeavesANoteOpenAsAWindow() throws {
        let fixture = try Fixture()
        let note = try fixture.add("", isOpen: true)
        fixture.model.reload()
        fixture.model.openPanelIDs = [note.id]
        fixture.model.select(note.id)
        #expect(fixture.model.requestDeletionOfSelected() == .nothing)
        #expect(fixture.model.notes.count == 1)
    }

    @Test func requestingDeletionLeavesANoteTheSearchHides() throws {
        let fixture = try Fixture()
        let note = try fixture.add("")
        fixture.model.reload()
        fixture.model.select(note.id)
        fixture.model.searchText = "milch"
        #expect(fixture.model.requestDeletionOfSelected() == .nothing)
        #expect(fixture.model.notes.count == 1)
    }

    @Test func selectingANoteGivesItAnEditor() throws {
        let fixture = try Fixture()
        let note = try fixture.add("eins")
        fixture.model.reload()
        fixture.model.select(note.id)
        #expect(fixture.model.selectedID == note.id)
        #expect(fixture.model.editor?.note.id == note.id)
    }

    @Test func aNoteOpenAsPanelHasNoEditorHere() throws {
        let fixture = try Fixture()
        let note = try fixture.add("im Fenster", isOpen: true)
        fixture.model.reload()
        fixture.model.openPanelIDs = [note.id]
        fixture.model.select(note.id)
        #expect(fixture.model.selectedIsOpenInPanel)
        #expect(fixture.model.editor == nil)
    }

    @Test func whenAPanelClosesTheEditorComesBack() throws {
        let fixture = try Fixture()
        let note = try fixture.add("wechselt", isOpen: true)
        fixture.model.reload()
        fixture.model.openPanelIDs = [note.id]
        fixture.model.select(note.id)
        fixture.model.openPanelIDs = []
        #expect(fixture.model.editor?.note.id == note.id)
    }

    @Test func showingThePanelAsksTheApp() throws {
        let fixture = try Fixture()
        let note = try fixture.add("im Fenster", isOpen: true)
        var shown: Int64?
        fixture.model.showPanel = { shown = $0 }
        fixture.model.reload()
        fixture.model.select(note.id)
        fixture.model.showSelectedPanel()
        #expect(shown == note.id)
    }

    @Test func creatingANoteSelectsItAndDoesNotOpenAPanel() throws {
        let fixture = try Fixture()
        try fixture.add("alt")
        fixture.model.reload()
        fixture.model.createNote()
        #expect(fixture.model.notes.count == 2)
        let created = try #require(fixture.model.selected)
        #expect(!created.isOpen)
        #expect(fixture.model.editor?.note.id == created.id)
    }

    @Test func deletingTheSelectedNoteRemovesItFromTheList() throws {
        let fixture = try Fixture()
        let note = try fixture.add("weg")
        fixture.model.reload()
        fixture.model.select(note.id)
        #expect(fixture.model.editor?.delete() == true)
        #expect(fixture.model.notes.isEmpty)
        #expect(fixture.model.selectedID == nil)
        #expect(fixture.model.editor == nil)
    }

    @Test func movingTheSelectionWritesThePendingEdit() throws {
        let fixture = try Fixture()
        let first = try fixture.add("eins")
        let second = try fixture.add("zwei")
        fixture.model.reload()
        fixture.model.select(first.id)
        let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        view.isRichText = true
        let editor = try #require(fixture.model.editor)
        editor.textView = view
        view.textStorage?.setAttributedString(
            NSAttributedString(string: "geändert", attributes: NoteTextEditing.baseAttributes))
        editor.contentChanged()
        fixture.model.select(second.id)
        let stored = try #require(fixture.store.all().first { $0.id == first.id })
        #expect(NSAttributedString(rtf: stored.rtf, documentAttributes: nil)?.string == "geändert")
    }

    @Test func aSelectionThatNoLongerExistsIsDroppedOnReload() throws {
        let fixture = try Fixture()
        let note = try fixture.add("kurz")
        fixture.model.reload()
        fixture.model.select(note.id)
        try fixture.store.delete(id: note.id)
        fixture.model.reload()
        #expect(fixture.model.selectedID == nil)
        #expect(fixture.model.editor == nil)
    }

    @Test func switchingAwayAndBackShowsTheEditedTextAndColour() throws {
        let fixture = try Fixture()
        let first = try fixture.add("alt")
        let second = try fixture.add("zwei")
        fixture.model.reload()
        fixture.model.select(first.id)
        let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        view.isRichText = true
        let editor = try #require(fixture.model.editor)
        editor.textView = view
        view.textStorage?.setAttributedString(
            NSAttributedString(string: "neu", attributes: NoteTextEditing.baseAttributes))
        editor.contentChanged()
        editor.setColor(.purple)
        fixture.model.select(second.id)
        fixture.model.select(first.id)
        let reopened = try #require(fixture.model.editor)
        #expect(reopened.loadedText().string == "neu")
        #expect(reopened.color == .purple)
        #expect(NotesAreaModel.title(of: try #require(fixture.model.selected)) == "neu")
    }

    // MARK: - Detaching

    @Test func aSelectedNoteIsHandedToTheAppAsAPanel() throws {
        let fixture = try Fixture()
        let note = try fixture.add("lose")
        var opened: [Int64] = []
        fixture.model.detachPanel = { opened.append($0) }
        fixture.model.reload()
        #expect(!fixture.model.canDetachSelected)

        fixture.model.select(note.id)
        #expect(fixture.model.canDetachSelected)
        fixture.model.detachSelectedAsPanel()

        #expect(opened == [note.id])
    }

    @Test func aNoteThatIsAlreadyAPanelCannotBeDetachedAgain() throws {
        let fixture = try Fixture()
        let note = try fixture.add("offen", isOpen: true)
        var opened: [Int64] = []
        fixture.model.detachPanel = { opened.append($0) }
        fixture.model.openPanelIDs = [note.id]
        fixture.model.select(note.id)

        #expect(!fixture.model.canDetachSelected)
        fixture.model.detachSelectedAsPanel()
        #expect(opened.isEmpty)
    }

    @Test func detachingNeedsASelectionAndAnApp() throws {
        let fixture = try Fixture()
        let note = try fixture.add("lose")
        fixture.model.reload()
        fixture.model.select(note.id)
        // No app attached: there is nothing that could open the panel.
        #expect(!fixture.model.canDetachSelected)
        fixture.model.detachPanel = { _ in }
        fixture.model.select(nil)
        #expect(!fixture.model.canDetachSelected)
    }

    // MARK: - Row actions

    @Test func theRowActionFollowsThePanelStateAndTheApp() throws {
        let fixture = try Fixture()
        let loose = try fixture.add("lose")
        let open = try fixture.add("offen", isOpen: true)
        fixture.model.reload()
        #expect(fixture.model.rowAction(for: loose.id) == .unavailable)
        fixture.model.detachPanel = { _ in }
        #expect(fixture.model.rowAction(for: loose.id) == .detach)
        fixture.model.openPanelIDs = [open.id]
        #expect(fixture.model.rowAction(for: open.id) == .bringForward)
        #expect(fixture.model.rowAction(for: loose.id) == .detach)
    }

    @Test func detachingAfterSelectingAnotherNoteUsesTheRightID() throws {
        let fixture = try Fixture()
        let first = try fixture.add("eins")
        let second = try fixture.add("zwei")
        var opened: [Int64] = []
        fixture.model.detachPanel = { opened.append($0) }
        fixture.model.reload()
        fixture.model.select(first.id)
        fixture.model.select(second.id)
        fixture.model.detachSelectedAsPanel()
        #expect(opened == [second.id])
    }

    @Test func theRowActionActsOnThatRowNotOnTheSelectedOne() throws {
        let fixture = try Fixture()
        let first = try fixture.add("eins")
        let second = try fixture.add("zwei")
        var opened: [Int64] = []
        fixture.model.detachPanel = { opened.append($0) }
        fixture.model.reload()
        fixture.model.select(first.id)
        fixture.model.performRowAction(for: second.id)
        #expect(opened == [second.id])
        #expect(fixture.model.selectedID == second.id)
    }

    @Test func theRowActionOfAnOpenNoteBringsItsWindowForward() throws {
        let fixture = try Fixture()
        let first = try fixture.add("eins")
        let open = try fixture.add("offen", isOpen: true)
        var shown: [Int64] = []
        fixture.model.showPanel = { shown.append($0) }
        fixture.model.openPanelIDs = [open.id]
        fixture.model.select(first.id)
        fixture.model.performRowAction(for: open.id)
        #expect(shown == [open.id])
    }

    @Test func theRowActionDoesNothingWithoutAnApp() throws {
        let fixture = try Fixture()
        let first = try fixture.add("eins")
        let second = try fixture.add("zwei")
        fixture.model.reload()
        fixture.model.select(first.id)
        fixture.model.performRowAction(for: second.id)
        #expect(fixture.model.selectedID == first.id)
    }
}

// MARK: - Copying

extension NotesAreaModelTests {
    private func textView(showing text: String) -> NoteTextView {
        let view = NoteTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        view.isRichText = true
        view.textStorage?.setAttributedString(
            NSAttributedString(string: text, attributes: NoteTextEditing.baseAttributes))
        return view
    }

    @Test func copyingANoteCopiesTheClickedOneAsPlainTextOnly() throws {
        let fixture = try Fixture()
        let first = try fixture.add("eins\nzweite Zeile")
        let second = try fixture.add("zwei")
        fixture.model.reload()
        fixture.model.select(second.id)

        #expect(fixture.model.copyNote(first.id))

        #expect(fixture.pasteboard.string(forType: .string) == "eins\nzweite Zeile")
        let types = try #require(fixture.pasteboard.types)
        #expect(types.contains(.init(OwnCopyWriter.markerType)))
        #expect(!types.contains(.rtf))
    }

    @Test func copyingTheEditedNoteIncludesUnsavedChanges() throws {
        let fixture = try Fixture()
        let note = try fixture.add("alt")
        fixture.model.reload()
        fixture.model.select(note.id)
        let view = textView(showing: "noch nicht gespeichert")
        let editor = try #require(fixture.model.editor)
        editor.textView = view
        editor.contentChanged()

        #expect(fixture.model.copyNote(note.id))

        #expect(fixture.pasteboard.string(forType: .string) == "noch nicht gespeichert")
    }

    @Test func copyingTheSelectedNoteBeforeItsTextViewLoadedUsesTheStoredText() throws {
        let fixture = try Fixture()
        let note = try fixture.add("gespeichert")
        fixture.model.reload()
        fixture.model.select(note.id)

        #expect(fixture.model.copyNote(note.id))

        #expect(fixture.pasteboard.string(forType: .string) == "gespeichert")
    }

    @Test func copyingANoteOpenAsAWindowTakesTheTextOfTheWindow() throws {
        let fixture = try Fixture()
        let note = try fixture.add("alt", isOpen: true)
        fixture.model.openPanelIDs = [note.id]
        fixture.model.reload()
        let editor = NoteEditorModel(note: note, store: fixture.store)
        let view = textView(showing: "im Fenster geändert")
        editor.textView = view
        fixture.model.panelText = { $0 == note.id ? editor.currentText : nil }

        #expect(fixture.model.copyNote(note.id))

        #expect(fixture.pasteboard.string(forType: .string) == "im Fenster geändert")
    }

    @Test(arguments: ["", "  \n\t "])
    func copyingAnEmptyNoteLeavesTheClipboardAlone(text: String) throws {
        let fixture = try Fixture()
        let note = try fixture.add(text)
        fixture.model.reload()
        let before = fixture.pasteboard.changeCount

        #expect(!fixture.model.copyNote(note.id))

        #expect(fixture.pasteboard.changeCount == before)
    }

    @Test func copyingANoteReportsANote() throws {
        let fixture = try Fixture()
        let note = try fixture.add("eins")
        fixture.model.reload()
        var copied: [CopiedItem] = []
        fixture.model.onCopied = { copied.append($0) }

        fixture.model.copyNote(note.id)

        #expect(copied == [.note])
    }

    @Test func anEmptyOrUnknownNoteReportsNothing() throws {
        let fixture = try Fixture()
        let note = try fixture.add("  \n ")
        fixture.model.reload()
        var copied: [CopiedItem] = []
        fixture.model.onCopied = { copied.append($0) }

        fixture.model.copyNote(note.id)
        fixture.model.copyNote(9_999)

        #expect(copied.isEmpty)
    }

    @Test func copyingAnUnknownNoteDoesNothing() throws {
        let fixture = try Fixture()
        let before = fixture.pasteboard.changeCount

        #expect(!fixture.model.copyNote(9_999))

        #expect(fixture.pasteboard.changeCount == before)
    }
}

// MARK: - Search

extension NotesAreaModelTests {
    @Test func searchFiltersByTextCaseInsensitivelyWithAllTerms() throws {
        let fixture = try Fixture()
        try fixture.add("Einkaufsliste\nMilch und Brot")
        try fixture.add("Ideen\nBrot backen")
        fixture.model.reload()
        fixture.model.searchText = "BROT"
        #expect(fixture.model.visibleNotes.count == 2)
        fixture.model.searchText = "milch  brot"
        #expect(fixture.model.visibleNotes.count == 1)
        fixture.model.searchText = "nirgends"
        #expect(fixture.model.visibleNotes.isEmpty)
        #expect(fixture.model.notes.count == 2)
    }

    @Test func aBlankSearchShowsEveryNote() throws {
        let fixture = try Fixture()
        try fixture.add("eins")
        try fixture.add("zwei")
        fixture.model.reload()
        fixture.model.searchText = "   "
        #expect(fixture.model.visibleNotes.count == 2)
    }

    @Test func thePlaceholderTitleIsNotSearchable() throws {
        let fixture = try Fixture()
        try fixture.store.setOpen(id: try fixture.store.create().id, false)
        fixture.model.reload()
        fixture.model.searchText = "Leere"
        #expect(fixture.model.visibleNotes.isEmpty)
    }

    @Test func aHiddenSelectionKeepsItsEditorAndReturnsOnClear() throws {
        let fixture = try Fixture()
        let milk = try fixture.add("Milch")
        try fixture.add("Brot")
        fixture.model.reload()
        fixture.model.select(milk.id)
        fixture.model.searchText = "brot"
        #expect(fixture.model.isSelectionHiddenBySearch)
        fixture.model.selectFromList(nil)
        #expect(fixture.model.selectedID == milk.id)
        #expect(fixture.model.editor?.note.id == milk.id)
        fixture.model.searchText = ""
        #expect(!fixture.model.isSelectionHiddenBySearch)
        #expect(fixture.model.visibleNotes.contains { $0.id == milk.id })
    }

    @Test func selectingAnotherVisibleRowWorksWhileFiltering() throws {
        let fixture = try Fixture()
        let milk = try fixture.add("Milch")
        let bread = try fixture.add("Brot")
        fixture.model.reload()
        fixture.model.select(milk.id)
        fixture.model.searchText = "brot"
        fixture.model.selectFromList(bread.id)
        #expect(fixture.model.selectedID == bread.id)
    }

    @Test func clearingAVisibleSelectionStillDeselects() throws {
        let fixture = try Fixture()
        let milk = try fixture.add("Milch")
        fixture.model.reload()
        fixture.model.select(milk.id)
        fixture.model.selectFromList(nil)
        #expect(fixture.model.selectedID == nil)
    }

    @Test func creatingANoteClearsTheSearchAndSelectsIt() throws {
        let fixture = try Fixture()
        try fixture.add("Milch")
        fixture.model.reload()
        fixture.model.searchText = "milch"
        fixture.model.createNote()
        #expect(fixture.model.searchText.isEmpty)
        #expect(fixture.model.selectedID == fixture.model.notes.last?.id)
        #expect(fixture.model.visibleNotes.contains { $0.id == fixture.model.selectedID })
    }

    @Test func reloadKeepsTheSearchAndSeesStoredChanges() throws {
        let fixture = try Fixture()
        let note = try fixture.add("Milch")
        fixture.model.reload()
        fixture.model.searchText = "butter"
        fixture.model.reload()
        #expect(fixture.model.searchText == "butter")
        #expect(fixture.model.visibleNotes.isEmpty)
        let rtf = try NSAttributedString(string: "Butter").data(
            from: NSRange(location: 0, length: 6),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        try fixture.store.setContent(id: note.id, rtf: rtf, now: Date().addingTimeInterval(5))
        fixture.model.reload()
        #expect(fixture.model.visibleNotes.map(\.id) == [note.id])
    }

    // MARK: - Columns and sorting

    @Test func aNoteKnowsItsLengthInCharacters() throws {
        let fixture = try Fixture()
        let note = try fixture.add("Hallo Welt")
        fixture.model.reload()
        #expect(fixture.model.characterCount(of: note.id) == 10)
    }

    @Test func theLengthLabelNamesTheCharacters() throws {
        let fixture = try Fixture()
        let note = try fixture.add("Hallo Welt")
        let empty = try fixture.add("")
        fixture.model.reload()
        #expect(fixture.model.lengthLabel(of: note.id) == "10 Zeichen")
        #expect(fixture.model.lengthLabel(of: empty.id) == "0 Zeichen")
    }

    @Test func aColourChosenInTheEditorShowsInTheListAtOnce() throws {
        let fixture = try Fixture()
        let note = try fixture.add("eins")
        fixture.model.reload()
        fixture.model.select(note.id)
        let before = try #require(fixture.model.notes.first { $0.id == note.id }).color
        let chosen: NoteColor = before == .blue ? .pink : .blue
        try #require(fixture.model.editor).setColor(chosen)
        #expect(fixture.model.notes.first { $0.id == note.id }?.color == chosen)
        fixture.model.reload()
        #expect(fixture.model.notes.first { $0.id == note.id }?.color == chosen)
    }

    @Test func anEmptyNoteHasNoLength() throws {
        let fixture = try Fixture()
        let note = try fixture.add("")
        fixture.model.reload()
        #expect(fixture.model.characterCount(of: note.id) == 0)
    }

    @Test func aNoteIsAWindowWhileItsPanelIsOpen() throws {
        let fixture = try Fixture()
        let note = try fixture.add("eins")
        fixture.model.reload()
        #expect(!fixture.model.isWindow(note.id))
        fixture.model.openPanelIDs = [note.id]
        #expect(fixture.model.isWindow(note.id))
    }

    /// Three notes created on day 1, 2 and 3 whose last changes are in a different order:
    /// "eins" changed last, then "drei", then "zwei".
    private func datedNotes(_ fixture: Fixture) throws -> (eins: Note, zwei: Note, drei: Note) {
        let day: (Int) -> Date = {
            Date(timeIntervalSince1970: 1_800_000_000 + Double($0) * 86_400)
        }
        let eins = try fixture.add("eins", created: day(1))
        let zwei = try fixture.add("zwei", created: day(2))
        let drei = try fixture.add("drei", created: day(3))
        for (note, changed) in [(eins, 30), (zwei, 10), (drei, 20)] {
            try fixture.store.setContent(id: note.id, rtf: note.rtf, now: day(changed))
        }
        fixture.model.reload()
        return (eins, zwei, drei)
    }

    @Test func notesAreSortedByLastChangeNewestFirstByDefault() throws {
        let fixture = try Fixture()
        let notes = try datedNotes(fixture)
        #expect(
            fixture.model.visibleNotes.map(\.id) == [notes.eins.id, notes.drei.id, notes.zwei.id])
    }

    @Test func notesCanBeSortedByLastChangeOldestFirst() throws {
        let fixture = try Fixture()
        let notes = try datedNotes(fixture)
        fixture.model.setSort(.updated, ascending: true)
        #expect(
            fixture.model.visibleNotes.map(\.id) == [notes.zwei.id, notes.drei.id, notes.eins.id])
    }

    @Test func notesCanBeSortedByCreationDateInBothDirections() throws {
        let fixture = try Fixture()
        let notes = try datedNotes(fixture)
        fixture.model.setSort(.created, ascending: true)
        #expect(
            fixture.model.visibleNotes.map(\.id) == [notes.eins.id, notes.zwei.id, notes.drei.id])
        fixture.model.setSort(.created, ascending: false)
        #expect(
            fixture.model.visibleNotes.map(\.id) == [notes.drei.id, notes.zwei.id, notes.eins.id])
    }

    @Test func notesThatTieComeLastChangedFirst() throws {
        let fixture = try Fixture()
        let notes = try datedNotes(fixture)
        // None is open as a window, so every note ties on that column.
        fixture.model.setSort(.window, ascending: true)
        #expect(
            fixture.model.visibleNotes.map(\.id) == [notes.eins.id, notes.drei.id, notes.zwei.id])
    }

    @Test func notesCanBeSortedByTitle() throws {
        let fixture = try Fixture()
        try fixture.add("Zebra")
        try fixture.add("apfel")
        try fixture.add("Mango")
        fixture.model.reload()
        fixture.model.setSort(.title, ascending: true)
        #expect(
            fixture.model.visibleNotes.map(NotesAreaModel.title(of:)) == [
                "apfel", "Mango", "Zebra",
            ])
        fixture.model.setSort(.title, ascending: false)
        #expect(
            fixture.model.visibleNotes.map(NotesAreaModel.title(of:)) == [
                "Zebra", "Mango", "apfel",
            ])
    }

    @Test func windowNotesComeFirstWhenSortedByWindowDescending() throws {
        let fixture = try Fixture()
        try fixture.add("a")
        let window = try fixture.add("b")
        fixture.model.reload()
        fixture.model.openPanelIDs = [window.id]
        fixture.model.setSort(.window, ascending: false)
        #expect(fixture.model.visibleNotes.first?.id == window.id)
    }

    @Test func sortingKeepsTheSelectionAndTheSearch() throws {
        let fixture = try Fixture()
        let note = try fixture.add("Apfel")
        try fixture.add("Birne")
        fixture.model.reload()
        fixture.model.select(note.id)
        fixture.model.searchText = "apfel"
        fixture.model.setSort(.title, ascending: false)
        #expect(fixture.model.selectedID == note.id)
        #expect(fixture.model.visibleNotes.map(\.id) == [note.id])
    }
}
