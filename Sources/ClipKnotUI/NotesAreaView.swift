import ClipKnotCore
import SwiftUI

/// The notes area: every note in a list, the selected one next to it.
struct NotesAreaView: View {
    @Bindable var model: NotesAreaModel

    var body: some View {
        AreaColumns(area: "notes", isEmpty: model.notes.isEmpty) {
            ContentUnavailableView(
                model.loadFailed ? "Notizen nicht lesbar" : "Keine Notizen",
                systemImage: "note.text",
                description: Text(
                    model.loadFailed
                        ? "Die Notizen konnten nicht geladen werden."
                        : "Lege oben eine Notiz an oder drücke ⌃⌥K."))
        } list: {
            list
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItemGroup {
                HelpButton(text: HelpTexts.notes)
                Button("Neue Notiz", systemImage: "plus") { model.createNote() }
                Button("Als schwebende Notiz lösen", systemImage: "macwindow.badge.plus") {
                    model.detachSelectedAsPanel()
                }
                .disabled(!model.canDetachSelected)
                .help("Die gewählte Notiz als schwebende Notiz in einem eigenen Fenster öffnen")
            }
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
        List(selection: Binding(get: { model.selectedID }, set: { model.select($0) })) {
            ForEach(model.notes, id: \.id) { note in
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color(nsColor: note.color.paperColor))
                        .overlay(Circle().stroke(.secondary.opacity(0.4)))
                        .frame(width: 12, height: 12)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(NotesAreaModel.title(of: note)).lineLimit(1)
                        Text(SnippetsModel.relativeDate(note.updatedAt))
                            .font(AreaFont.detail)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.openPanelIDs.contains(note.id) {
                        Image(systemName: "macwindow")
                            .foregroundStyle(.secondary)
                            .help("Als Fenster geöffnet")
                    }
                }
                .tag(note.id)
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
                description: Text("Wähle links eine Notiz."))
        }
    }
}
