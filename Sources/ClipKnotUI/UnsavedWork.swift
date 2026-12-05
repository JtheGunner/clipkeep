/// What quitting would lose, counted after everything that can be saved has been saved.
public struct UnsavedWork: Equatable, Sendable {
    public let comments: Int
    public let templates: Int
    public let notes: Int

    /// What is unsaved, in words for the user; nil when there is nothing.
    public var summary: String? {
        let parts = [
            Self.part(comments, one: "Snippet-Kommentar", many: "Snippet-Kommentare"),
            Self.part(templates, one: "Template", many: "Templates"),
            Self.part(notes, one: "Notiz", many: "Notizen"),
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    private static func part(_ count: Int, one: String, many: String) -> String? {
        count == 0 ? nil : "\(count) \(count == 1 ? one : many)"
    }

    /// Saves the pending comment and note texts, then counts what is still not stored. Templates
    /// are stored only through their save button, so their drafts are never saved here.
    @MainActor
    static func afterSaving(
        snippets: SnippetsModel?, templates: TemplatesModel?, notes: NotesAreaModel?,
        noteWindows: [NoteEditorModel]
    ) -> UnsavedWork {
        snippets?.saveBeforeQuit()
        notes?.flush()
        let lostWindows = noteWindows.filter { $0.flushAndCheckForLoss() }
        return UnsavedWork(
            comments: snippets?.unsavedCommentCount ?? 0,
            templates: templates?.unsavedDraftCount ?? 0,
            notes: (notes?.unsavedNoteCount ?? 0) + lostWindows.count)
    }
}

extension AppServicesModel {
    /// `UnsavedWork` of the areas and of the note windows; the areas exist once the database is
    /// open.
    public func saveBeforeQuit(noteWindows: [NoteEditorModel]) -> UnsavedWork {
        UnsavedWork.afterSaving(
            snippets: services?.snippets, templates: services?.templates, notes: services?.notes,
            noteWindows: noteWindows)
    }
}
