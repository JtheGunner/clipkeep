import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

/// The notes area in a window that is never shown, with one note per text.
@MainActor private struct HostedNotesArea {
    let model: NotesAreaModel
    let window: HostedAreaWindow

    init(texts: [String]) async throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotesAreaViewTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        let store = NoteStore(database: database)
        for text in texts {
            let rtf = try NSAttributedString(string: text).data(
                from: NSRange(location: 0, length: (text as NSString).length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            let note = try store.create(rtf: rtf)
            try store.setOpen(id: note.id, false)
        }
        let pasteboard = NSPasteboard(
            name: NSPasteboard.Name("notes-view-test-\(UUID().uuidString)"))
        model = NotesAreaModel(store: store, copyWriter: OwnCopyWriter(pasteboard: pasteboard))
        window = try await HostedAreaWindow(NotesAreaView(model: model))
    }
}

@MainActor
@Suite("Notes area", .serialized)
struct NotesAreaViewTests {
    @Test func theDeleteKeyAsksBeforeDeletingANoteWithText() async throws {
        let area = try await HostedNotesArea(texts: ["Milch"])
        try await area.window.selectListRow(0)
        #expect(area.model.editor != nil)

        try await area.window.pressBackspace()
        try await area.window.pressBackspace(isRepeat: true)

        #expect(area.window.requestedDialogs == 1)
        #expect(area.model.notes.count == 1)
    }

    @Test func theDeleteKeyRemovesAnEmptyNoteAtOnce() async throws {
        let area = try await HostedNotesArea(texts: [""])
        try await area.window.selectListRow(0)

        try await area.window.pressBackspace()

        #expect(area.model.notes.isEmpty)
        #expect(area.window.requestedDialogs == 0)
    }

    /// Empty notes go without a dialog, so nothing else stops a held key.
    @Test func aHeldDeleteKeyRemovesOneEmptyNoteOnly() async throws {
        let area = try await HostedNotesArea(texts: ["", "", ""])
        try await area.window.selectListRow(1)

        try await area.window.pressBackspace()
        try await area.window.pressBackspace(isRepeat: true)
        try await area.window.pressBackspace(isRepeat: true)

        #expect(area.model.notes.count == 2)
        #expect(area.model.selectedID == nil)
    }

    @Test func backspaceInTheNoteDeletesACharacterAndNotTheNote() async throws {
        let area = try await HostedNotesArea(texts: ["Milch"])
        try await area.window.selectListRow(0)
        let text = try await area.window.focusEditor(holding: "Milch")

        try await area.window.pressBackspace()

        #expect(text.string == "Milc")
        #expect(area.window.requestedDialogs == 0)
        #expect(area.model.notes.count == 1)
    }

    /// An empty note is deleted without asking, so the key must not reach the list from the text.
    @Test func backspaceInAnEmptyNoteKeepsTheNote() async throws {
        let area = try await HostedNotesArea(texts: [""])
        try await area.window.selectListRow(0)
        _ = try await area.window.focusEditor(holding: "")

        try await area.window.pressBackspace()

        #expect(area.model.notes.count == 1)
    }
}
