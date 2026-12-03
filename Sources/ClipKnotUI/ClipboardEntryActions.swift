import SwiftUI

/// What the actions on an entry ask the area to do: they open sheets, dialogs and panels that
/// belong to the area, not to the actions.
struct ClipboardActionHandlers {
    var newPasteboard: () -> Void
    var export: () -> Void
    var saveImage: () -> Void
    var chooseSnippetLanguage: () -> Void
    var confirmNotSecret: () -> Void
    var renameTopic: () -> Void
    var mergeTopic: () -> Void
    var moveSession: () -> Void
}

/// The actions on one clipboard entry. The buttons above the detail and the context menu of a list
/// row both show this one list, so they cannot drift apart. `prepare` runs before an action and
/// makes the entry the shown one: the menu acts on the clicked row, which need not be selected.
struct ClipboardEntryActions: View {
    let model: ClipboardModel
    let state: EntryActionState
    let handlers: ClipboardActionHandlers
    var prepare: () -> Void = {}

    var body: some View {
        Button("Kopieren", systemImage: "doc.on.doc") {
            prepare()
            model.copySelected()
        }
        .disabled(!state.canCopy)
        Button(
            state.isPinned ? "Lösen" : "Anheften", systemImage: state.isPinned ? "pin.slash" : "pin"
        ) {
            prepare()
            model.togglePinned()
        }
        .disabled(!state.hasEntry)
        Button(
            state.isStarred ? "Markierung entfernen" : "Markieren",
            systemImage: state.isStarred ? "star.slash" : "star"
        ) {
            prepare()
            model.toggleStarred()
        }
        .disabled(!state.hasEntry)
        if model.pasteboardsEnabled { pasteboardMenu }
        topicMenu
        Button("Als Snippet speichern", systemImage: "chevron.left.forwardslash.chevron.right") {
            prepare()
            if model.saveAsSnippet() { handlers.chooseSnippetLanguage() }
        }
        .disabled(!state.canCopy)
        if model.notesEnabled {
            Button("Als Notiz speichern", systemImage: "note.text") {
                prepare()
                model.saveAsNote()
            }
            .disabled(!state.canSaveAsNote)
        }
        if state.isImage {
            Button("Als Datei speichern …", systemImage: "square.and.arrow.down") {
                prepare()
                handlers.saveImage()
            }
        }
        Button("Löschen", systemImage: "trash") {
            prepare()
            model.deleteSelected()
        }
        .disabled(!state.hasEntry)
        if model.lastDeletedID != nil {
            Button("Löschen rückgängig", systemImage: "arrow.uturn.backward") { model.undoDelete() }
        }
        Button("Exportieren …", systemImage: "square.and.arrow.up", action: handlers.export)
            .disabled(!model.canExport)
        if state.showsSecretActions {
            Button("Aus Bitwarden abrufen", systemImage: "key") {
                prepare()
                model.fetchSecret()
            }
            .disabled(model.isWorkingOnSecret)
            Button("Kein Secret", systemImage: "lock.open") {
                prepare()
                handlers.confirmNotSecret()
            }
            .disabled(model.isWorkingOnSecret)
        }
    }

    /// The session and the topic of the entry: where the actions of the former sidebar live.
    private var topicMenu: some View {
        Menu("Thema", systemImage: "tag") {
            Button("Thema umbenennen …") {
                prepare()
                handlers.renameTopic()
            }
            Button("Mit anderem Thema zusammenführen …") {
                prepare()
                handlers.mergeTopic()
            }
            Divider()
            Button("Session in anderes Thema verschieben …") {
                prepare()
                handlers.moveSession()
            }
            Button("Eigenes Thema aus der Session machen") {
                prepare()
                model.splitShownSession()
            }
        }
        .fixedSize()
        .disabled(!state.hasEntry)
    }

    private var pasteboardMenu: some View {
        Menu("Pasteboard", systemImage: "rectangle.stack") {
            ForEach(model.pasteboardChoices, id: \.id) { board in
                Toggle(
                    board.name,
                    isOn: Binding(
                        get: { state.memberships.contains(board.id) },
                        set: { _ in
                            prepare()
                            model.togglePasteboard(board)
                        }))
            }
            if !model.pasteboardChoices.isEmpty { Divider() }
            Button("Neues Pasteboard …") {
                prepare()
                handlers.newPasteboard()
            }
        }
        .fixedSize()
        .disabled(!state.hasEntry)
    }
}
