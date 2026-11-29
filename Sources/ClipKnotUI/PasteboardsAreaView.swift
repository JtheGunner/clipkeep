import ClipKnotCore
import SwiftUI

/// The pasteboards area: the pasteboards on the left, the entries of the selected one on the
/// right. Entries are added to a pasteboard from the clipboard history.
struct PasteboardsAreaView: View {
    @Bindable var model: PasteboardsModel
    @State private var request: Request?
    @State private var confirmsDeletion = false

    /// What the open sheet asks for.
    private enum Request: Identifiable {
        case create
        case rename(current: String)
        case shortcut(contentID: Int64)

        var id: String {
            switch self {
            case .create: "create"
            case .rename: "rename"
            case .shortcut(let contentID): "shortcut-\(contentID)"
            }
        }
    }

    var body: some View {
        AreaColumns(area: "pasteboards", isEmpty: model.boards.isEmpty) {
            ContentUnavailableView(
                "Keine Pasteboards", systemImage: "rectangle.stack",
                description: Text("Lege oben ein Pasteboard an."))
        } list: {
            boards
        } detail: {
            entries
        }
        .toolbar {
            ToolbarItemGroup {
                HelpButton(text: HelpTexts.pasteboards)
                Button("Neues Pasteboard", systemImage: "plus") { open(.create) }
                Button("Umbenennen", systemImage: "pencil") {
                    if let board = selectedBoard { open(.rename(current: board.name)) }
                }
                .disabled(selectedBoard == nil)
                Button("Löschen", systemImage: "trash") { confirmsDeletion = true }
                    .disabled(selectedBoard == nil)
            }
        }
        .sheet(item: $request, onDismiss: { model.problem = nil }) { request in
            sheet(for: request)
        }
        .confirmationDialog(
            "Pasteboard „\(selectedBoard?.name ?? "")“ löschen?", isPresented: $confirmsDeletion,
            titleVisibility: .visible
        ) {
            Button("Löschen", role: .destructive) { model.deleteSelected() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text(
                "Die Einträge bleiben in der Zwischenablage, sind aber nicht mehr vor dem automatischen Aufräumen geschützt und verlieren ihre Kürzel."
            )
        }
        .alert(
            "Pasteboard nicht geändert",
            isPresented: Binding(
                get: { model.problem != nil && request == nil },
                set: { if !$0 { model.problem = nil } })
        ) {
            Button("OK") { model.problem = nil }
        } message: {
            Text(model.problem ?? "")
        }
        .task { model.reload() }
    }

    private var selectedBoard: NamedPasteboard? {
        model.boards.first { $0.id == model.selectedID }
    }

    private var boards: some View {
        List(selection: Binding(get: { model.selectedID }, set: { model.select($0) })) {
            ForEach(model.boards, id: \.id) { board in
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.stack")
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(board.name).lineLimit(1)
                        Text(PasteboardsModel.countLabel(board.entryCount))
                            .font(AreaFont.detail)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
                .tag(board.id)
                .contextMenu {
                    EntryMenuButton(title: "Umbenennen …", systemImage: "pencil") {
                        model.select(board.id)
                        open(.rename(current: board.name))
                    }
                    EntryDeleteMenuButton {
                        model.select(board.id)
                        confirmsDeletion = true
                    }
                }
            }
        }
    }

    @ViewBuilder private var entries: some View {
        if selectedBoard == nil {
            ContentUnavailableView(
                "Kein Pasteboard gewählt", systemImage: "rectangle.stack",
                description: Text("Wähle links ein Pasteboard."))
        } else if model.entries.isEmpty {
            ContentUnavailableView(
                "Keine Einträge", systemImage: "tray",
                description: Text("Füge Einträge in der Zwischenablage über „Pasteboard“ hinzu."))
        } else {
            List(model.entries, id: \.contentID) { entry in
                HStack(spacing: 8) {
                    entryIcon(entry)
                    Text(PasteboardsModel.title(of: entry.text)).lineLimit(1)
                    Spacer()
                    if let shortcut = entry.shortcut {
                        Text(shortcut)
                            .font(AreaFont.codeLabel)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                }
                .contextMenu {
                    EntryMenuButton(title: "Kürzel festlegen …", systemImage: "command") {
                        open(.shortcut(contentID: entry.contentID))
                    }
                    if entry.shortcut != nil {
                        EntryMenuButton(title: "Kürzel entfernen", systemImage: "xmark.circle") {
                            model.clearShortcut(for: entry.contentID)
                        }
                    }
                    EntryDeleteMenuButton("Aus Pasteboard entfernen") {
                        model.removeEntry(entry.contentID)
                    }
                }
            }
        }
    }

    /// The type icon, or the colour swatch or image thumbnail, like a row of the clipboard list.
    @ViewBuilder private func entryIcon(_ entry: PasteboardEntry) -> some View {
        let preview = EntryPreview(kind: entry.kind, text: entry.text)
        if preview == .none {
            Image(systemName: ClipboardRow.symbolName(for: entry.kind))
                .foregroundStyle(.tint)
                .frame(width: 20)
        } else {
            EntryPreviewView(
                thumbnail: model.thumbnailLoader, preview: preview, contentID: entry.contentID,
                maxPixel: Int(ClipboardEntryRowView.previewSide) * 2
            )
            .frame(
                width: ClipboardEntryRowView.previewSide, height: ClipboardEntryRowView.previewSide)
        }
    }

    private func open(_ request: Request) {
        model.problem = nil
        self.request = request
    }

    @ViewBuilder private func sheet(for request: Request) -> some View {
        switch request {
        case .create:
            TextInputSheet(
                title: "Neues Pasteboard", detail: "Name des Pasteboards", confirmTitle: "Anlegen",
                problem: model.problem
            ) { model.create(name: $0) }
        case .rename(let current):
            TextInputSheet(
                title: "Pasteboard umbenennen", detail: "Neuer Name", confirmTitle: "Umbenennen",
                initialText: current, problem: model.problem
            ) { model.renameSelected(to: $0) }
        case .shortcut(let contentID):
            TextInputSheet(
                title: "Kürzel festlegen",
                detail:
                    "Ein Wort aus Buchstaben, Ziffern, - oder _. In der Suchpalette einfach eintippen, der Eintrag steht dann ganz oben.",
                confirmTitle: "Festlegen", problem: model.problem
            ) { model.setShortcut($0, for: contentID) }
        }
    }
}
