import ClipKnotCore
import SwiftUI

/// The pasteboards area: the pasteboards on top, the entries of the selected one below. Entries are added to a pasteboard from the clipboard history.
struct PasteboardsAreaView: View {
    @Bindable var model: PasteboardsModel
    @State private var request: Request?
    /// The pasteboard the open confirmation is about; nil while no deletion is asked.
    @State private var pendingDeletion: NamedPasteboard?

    /// What the open sheet asks for.
    private enum Request: Identifiable {
        case create
        case rename(id: Int64, current: String)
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
        AreaListDetail(area: "pasteboards", isEmpty: model.boards.isEmpty) {
            AreaEmptyState.pasteboards
        } list: {
            boards
        } detail: {
            entries
        }
        .toolbar {
            AreaToolbar(
                search: AreaToolbarSearch(
                    text: $model.searchText, prompt: "Pasteboards durchsuchen"),
                help: HelpTexts.pasteboards,
                actions: {
                    Button("Neues Pasteboard", systemImage: "plus") { open(.create) }
                }
            )
        }
        .sheet(item: $request, onDismiss: { model.problem = nil }) { request in
            sheet(for: request)
        }
        .confirmationDialog(
            "Pasteboard „\(pendingDeletion?.name ?? "")“ löschen?",
            isPresented: Binding(
                get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } }),
            titleVisibility: .visible, presenting: pendingDeletion
        ) { board in
            Button("Löschen", role: .destructive) { model.delete(id: board.id) }
            Button("Abbrechen", role: .cancel) {}
        } message: { _ in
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

    /// The Delete key: asks about the selected pasteboard, if there is one and it is not hidden
    /// by the search.
    private func askToDeleteSelected() {
        pendingDeletion = model.selectedVisibleBoard
    }

    private var boards: some View {
        AreaTable(
            area: "pasteboards", rows: model.visibleBoards,
            selection: Binding(get: { model.selectedID }, set: { model.selectFromList($0) }),
            empty: .searched(
                total: model.boards.count, visible: model.visibleBoards.count,
                usual: .pasteboards),
            onDelete: askToDeleteSelected,
            onOpen: { _ in },
            menu: { id in
                if let board = model.visibleBoards.first(where: { $0.id == id }) {
                    EntryMenuButton(title: "Umbenennen …", systemImage: "pencil") {
                        open(.rename(id: board.id, current: board.name))
                    }
                    EntryDeleteMenuButton {
                        pendingDeletion = board
                    }
                }
            },
            columns: {
                TableColumn("Pasteboard") { board in
                    AreaPrimaryCell(
                        leading: .symbol("rectangle.stack"), title: board.name,
                        subtitle: PasteboardsModel.countLabel(board.entryCount))
                }
                .disabledCustomizationBehavior(.visibility)
                .customizationID("title")
                TableColumn("Angelegt") { AreaDateCell(date: $0.createdAt, style: .absolute) }
                    .width(.absoluteDate)
                    .customizationID("created")
                TableColumn("") { board in
                    AreaRowActionsCell {
                        EntryRowButton(title: "Umbenennen …", systemImage: "pencil") {
                            open(.rename(id: board.id, current: board.name))
                        }
                        EntryRowButton(
                            title: "Löschen …", systemImage: "trash", role: .destructive
                        ) {
                            pendingDeletion = board
                        }
                    }
                }
                .width(.actions)
                .disabledCustomizationBehavior(.all)
                .customizationID("actions")
            })
    }

    @ViewBuilder private var entries: some View {
        if selectedBoard == nil {
            ContentUnavailableView(
                "Kein Pasteboard gewählt", systemImage: "rectangle.stack",
                description: Text("Wähle oben ein Pasteboard."))
        } else if model.entries.isEmpty {
            ContentUnavailableView(
                "Keine Einträge", systemImage: "tray",
                description: Text("Füge Einträge in der Zwischenablage über „Pasteboard“ hinzu."))
        } else {
            List(model.entries, id: \.contentID) { entry in
                EntryRowLayout(minHeight: EntryRowMetrics.singleLineRowHeight) {
                    entryIcon(entry)
                } content: {
                    Text(PasteboardsModel.title(of: entry.text)).lineLimit(1)
                    Spacer()
                    if let shortcut = entry.shortcut {
                        Text(shortcut)
                            .font(AreaFont.codeLabel)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(AreaColor.chip.color, in: Capsule())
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
                .foregroundStyle(AreaTone.color(for: ContentKind(rawValue: entry.kind) ?? .text))
        } else {
            EntryPreviewView(
                thumbnail: model.thumbnailLoader, preview: preview, contentID: entry.contentID,
                maxPixel: Int(ClipboardEntryRowView.previewSide) * 2
            )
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
        case .rename(let id, let current):
            TextInputSheet(
                title: "Pasteboard umbenennen", detail: "Neuer Name", confirmTitle: "Umbenennen",
                initialText: current, problem: model.problem
            ) { model.rename(id: id, to: $0) }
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
