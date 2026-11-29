import SwiftUI

/// What stands in front of the title of a row of an `AreaList`.
enum AreaListLeading: Equatable {
    case none
    /// A symbol of the system symbol set.
    case symbol(String)
    /// A small coloured dot, like the paper colour of a note.
    case dot(Color)
}

/// The text a row of an `AreaList` shows. The subtitle is left out when there is none.
struct AreaListRowContent {
    var leading: AreaListLeading = .none
    let title: String
    var subtitle: String?
}

/// An empty state in the style of every area: a symbol, a title and one line of help.
struct AreaEmptyState: View, Equatable {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(description))
    }

    /// The notes area; also tells when the notes could not be read.
    static func notes(loadFailed: Bool) -> AreaEmptyState {
        AreaEmptyState(
            title: loadFailed ? "Notizen nicht lesbar" : "Keine Notizen", systemImage: "note.text",
            description: loadFailed
                ? "Die Notizen konnten nicht geladen werden."
                : "Lege oben eine Notiz an oder drücke ⌃⌥K.")
    }

    static let pasteboards = AreaEmptyState(
        title: "Keine Pasteboards", systemImage: "rectangle.stack",
        description: "Lege oben ein Pasteboard an.")

    /// A search that hides every item of a list that is not empty.
    static let noResults = AreaEmptyState(
        title: "Keine Treffer", systemImage: "magnifyingglass",
        description: "Ändere oder lösche den Suchbegriff.")

    /// The state of a searched list: no results when items exist but the search hides all of
    /// them, else the usual state of the area.
    static func searched(total: Int, visible: Int, usual: AreaEmptyState) -> AreaEmptyState {
        total > 0 && visible == 0 ? .noResults : usual
    }

    static let templates = AreaEmptyState(
        title: "Keine Templates", systemImage: "doc.text",
        description: "Lege rechts das erste Template an.")
}

/// The list column shared by the areas with a list on the left and a detail on the right: one
/// row layout (EntryRowLayout with the shared EntryRowMetrics), one selection and one row context
/// menu, so the notes, pasteboards and templates look alike. A row can carry a status accessory
/// and action buttons (EntryRowButton) at its trailing edge. While there are no items the list
/// shows its empty state.
struct AreaList<
    Item, ID: Hashable, Accessory: View, RowActions: View, MenuItems: View
>: View {
    let items: [Item]
    let id: KeyPath<Item, ID>
    @Binding var selection: ID?
    let onDelete: (() -> Void)?
    let empty: AreaEmptyState
    let content: (Item) -> AreaListRowContent
    let accessory: (Item) -> Accessory
    let rowActions: (Item) -> RowActions
    let menu: (Item) -> MenuItems

    /// Side of the colour dot of a note; it sits centred in the shared icon column.
    static var dotSize: CGFloat { 12 }

    /// onDelete runs for the Delete key on the selected row; leave it nil for lists whose
    /// rows cannot be deleted.
    init(
        items: [Item], id: KeyPath<Item, ID>, selection: Binding<ID?>,
        onDelete: (() -> Void)? = nil, empty: AreaEmptyState,
        content: @escaping (Item) -> AreaListRowContent,
        @ViewBuilder accessory: @escaping (Item) -> Accessory,
        @ViewBuilder rowActions: @escaping (Item) -> RowActions,
        @ViewBuilder menu: @escaping (Item) -> MenuItems
    ) {
        self.items = items
        self.id = id
        self._selection = selection
        self.onDelete = onDelete
        self.empty = empty
        self.content = content
        self.accessory = accessory
        self.rowActions = rowActions
        self.menu = menu
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(items, id: id) { item in
                row(for: item)
                    .tag(item[keyPath: id])
                    .contextMenu { menu(item) }
            }
        }
        .onDeleteCommand(perform: onDelete)
        .overlay {
            if items.isEmpty { empty }
        }
    }

    private func row(for item: Item) -> some View {
        let row = content(item)
        return EntryRowLayout {
            leading(row.leading)
        } content: {
            HStack(spacing: EntryRowMetrics.spacing) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title).lineLimit(1)
                    if let subtitle = row.subtitle {
                        Text(subtitle)
                            .font(AreaFont.detail)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                accessory(item)
                // The buttons keep their size; a long title is cut short instead.
                HStack(spacing: 4) { rowActions(item) }
                    .fixedSize()
                    .layoutPriority(1)
            }
        }
    }

    @ViewBuilder private func leading(_ leading: AreaListLeading) -> some View {
        switch leading {
        case .none:
            EmptyView()
        case .symbol(let name):
            Image(systemName: name)
                .foregroundStyle(.secondary)
        case .dot(let color):
            Circle()
                .fill(color)
                .overlay(Circle().stroke(AreaColor.separator.color))
                .frame(width: Self.dotSize, height: Self.dotSize)
        }
    }
}

extension AreaList where Accessory == EmptyView {
    init(
        items: [Item], id: KeyPath<Item, ID>, selection: Binding<ID?>,
        onDelete: (() -> Void)? = nil, empty: AreaEmptyState,
        content: @escaping (Item) -> AreaListRowContent,
        @ViewBuilder rowActions: @escaping (Item) -> RowActions,
        @ViewBuilder menu: @escaping (Item) -> MenuItems
    ) {
        self.init(
            items: items, id: id, selection: selection, onDelete: onDelete, empty: empty,
            content: content, accessory: { _ in EmptyView() }, rowActions: rowActions,
            menu: menu)
    }
}
