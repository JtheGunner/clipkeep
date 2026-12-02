import ClipKnotCore
import SwiftUI

/// The notes area: every note in a list, the selected one below it.
struct NotesAreaView: View {
    @Bindable var model: NotesAreaModel
    @State private var confirmsDeletion = false

    private typealias NoteSort = AreaTableSort<Note, NoteSortKey>

    var body: some View {
        AreaListDetail(area: "notes", isEmpty: model.notes.isEmpty) {
            AreaEmptyState.notes(loadFailed: model.loadFailed)
        } list: {
            list
        } detail: {
            detail
        }
        .toolbar {
            AreaToolbar(
                search: AreaToolbarSearch(text: $model.searchText, prompt: "Notizen durchsuchen"),
                help: HelpTexts.notes,
                actions: {
                    Button("Neue Notiz", systemImage: "plus") { model.createNote() }
                }
            )
        }
        .confirmationDialog("Notiz löschen?", isPresented: $confirmsDeletion) {
            Button("Löschen", role: .destructive) { model.editor?.delete() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Die Notiz wird endgültig gelöscht.")
        }
        .task { model.reload() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in model.reload() }
        .onDisappear { model.flush() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)
        ) { _ in model.flush() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in model.flush() }
    }

    private var list: some View {
        AreaTable(
            area: "notes", rows: model.visibleNotes,
            selection: Binding(get: { model.selectedID }, set: { model.selectFromList($0) }),
            defaultSort: NoteSort(key: .updated, order: .reverse),
            empty: .searched(
                total: model.notes.count, visible: model.visibleNotes.count,
                usual: .notes(loadFailed: model.loadFailed)),
            onSort: { model.setSort($0.key, ascending: $0.order == .forward) },
            onOpen: { _ in },
            menu: { id in
                if let note = model.visibleNotes.first(where: { $0.id == id }) {
                    rowMenu(for: note)
                }
            },
            columns: {
                TableColumn("Notiz", sortUsing: NoteSort(key: .title)) { note in
                    AreaPrimaryCell(
                        leading: .dot(Color(nsColor: note.color.paperColor)),
                        title: NotesAreaModel.title(of: note))
                }
                .width(min: 160, ideal: 260)
                .disabledCustomizationBehavior(.visibility)
                .customizationID("title")
                TableColumn("Länge", sortUsing: NoteSort(key: .length, order: .reverse)) { note in
                    Text("\(model.characterCount(of: note.id)) Zeichen")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .width(.size)
                .customizationID("length")
                TableColumn("Fenster", sortUsing: NoteSort(key: .window, order: .reverse)) { note in
                    if model.isWindow(note.id) {
                        Label("Offen", systemImage: "macwindow")
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .width(.shortLabel)
                .customizationID("window")
                TableColumn("Geändert", sortUsing: NoteSort(key: .updated, order: .reverse)) {
                    AreaDateCell(date: $0.updatedAt)
                }
                .width(.relativeDate)
                .customizationID("updated")
                TableColumn("Angelegt", sortUsing: NoteSort(key: .created, order: .reverse)) {
                    AreaDateCell(date: $0.createdAt, style: .absolute)
                }
                .width(.absoluteDate)
                .customizationID("created")
                TableColumn("") { note in
                    AreaRowActionsCell { rowAction(for: note) }
                }
                .width(.actions)
                .disabledCustomizationBehavior(.all)
                .customizationID("actions")
            })
    }

    /// The button of an open note shows the same macwindow symbol the old status accessory did.
    @ViewBuilder private func rowAction(for note: Note) -> some View {
        switch model.rowAction(for: note.id) {
        case .bringForward:
            EntryRowButton(title: "Fenster nach vorn holen", systemImage: "macwindow") {
                model.performRowAction(for: note.id)
            }
        case .detach:
            EntryRowButton(
                title: "Als schwebende Notiz lösen", systemImage: "macwindow.badge.plus"
            ) {
                model.performRowAction(for: note.id)
            }
        case .unavailable:
            EmptyView()
        }
    }

    /// The menu of a note row: what the detail offers, acting on the clicked note. A note open as
    /// a window has no editor here, so it can be brought forward but not deleted from the list.
    @ViewBuilder private func rowMenu(for note: Note) -> some View {
        switch model.rowAction(for: note.id) {
        case .bringForward:
            EntryMenuButton(
                title: "Fenster nach vorn holen", systemImage: "macwindow"
            ) {
                model.performRowAction(for: note.id)
            }
        case .detach, .unavailable:
            EntryMenuButton(
                title: "Als schwebende Notiz lösen", systemImage: "macwindow.badge.plus"
            ) {
                model.performRowAction(for: note.id)
            }
            .disabled(model.rowAction(for: note.id) == .unavailable)
            EntryDeleteMenuButton("Notiz löschen …") {
                model.select(note.id)
                if model.editor != nil { confirmsDeletion = true }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let editor = model.editor {
            NoteView(model: editor)
                .id(editor.note.id)
        } else if model.selectedIsOpenInPanel {
            ContentUnavailableView {
                Label("Als Fenster geöffnet", systemImage: "macwindow")
            } description: {
                Text("Diese Notiz wird in ihrem eigenen Fenster bearbeitet.")
            } actions: {
                Button("Fenster nach vorn holen") { model.showSelectedPanel() }
            }
        } else {
            ContentUnavailableView(
                "Keine Notiz gewählt", systemImage: "note.text",
                description: Text("Wähle oben eine Notiz."))
        }
    }
}
