import SwiftUI

/// The sort order a table header asks for. The model sorts; the comparator only carries the column
/// (as the area's own `Key`) and the direction between the header and the model.
struct AreaTableSort<Row, Key: Hashable & Codable & Sendable>: SortComparator, Hashable, Codable {
    var key: Key
    var order: SortOrder = .forward

    func compare(_ lhs: Row, _ rhs: Row) -> ComparisonResult { .orderedSame }
}

/// The sort key of a table none of whose columns sorts, such as the notes: one case, so the table
/// still has a comparator type to store.
enum AreaNoSortKey: String, Hashable, Codable {
    case none
}

/// The table every list of the areas is built from: one column per attribute, a sortable header,
/// one row height, selection, a row context menu, a double click, the Delete key and an empty
/// state. The area supplies the columns, so it decides which attributes it shows; everything
/// around them is shared, so the lists look and behave alike.
///
/// The look comes from `style` (row height, spacing, selection); a view picks a preset and puts
/// an `AreaPrimaryCell` in its first column to get the shared row.
///
/// A change of the table's width goes to the content column alone (see `AreaTableColumnFit`):
/// declare it first, with a minimum width and no maximum, and give the other columns an
/// `AreaColumnWidth`. A cell whose text may be cut shows it in a tooltip (see `AreaTooltip`).
///
/// The sort order and the column widths, order and visibility are remembered per `area`. Give each
/// column `.customizationID(...)` so its width can be stored. The table reports the sort order
/// through `onSort`: once on appear for a restored order, then at every change.
///
/// A pinned column header makes the system draw the toolbar above it slightly lighter than the
/// content. That is the system behaviour for every table and is the same in each area.
struct AreaTable<
    Row: Identifiable & Sendable, Key: Hashable & Codable & Sendable, Columns: TableColumnContent,
    RowMenu: View
>: View
where
    Row.ID: Codable,
    Columns.TableRowValue == Row,
    Columns.TableColumnSortComparator == AreaTableSort<Row, Key>
{
    typealias Sort = AreaTableSort<Row, Key>

    /// The shortest the table gets, so a few rows stay visible above a detail.
    static var minHeight: CGFloat { AreaTableStyle.minTableHeight }

    let rows: [Row]
    let style: AreaTableStyle
    @Binding var selection: Row.ID?
    let empty: AreaEmptyState
    /// False for a row that is no entry, such as a day header; it gets no hover.
    let isEntry: (Row) -> Bool
    let onSort: (Sort) -> Void
    let onDelete: (() -> Void)?
    let onOpen: (Row.ID) -> Void
    @ViewBuilder let menu: (Row.ID) -> RowMenu
    @ViewBuilder let columns: () -> Columns

    @State private var sortOrder: [Sort]
    @State private var customization: TableColumnCustomization<Row>
    private let store: AreaTableStore

    init(
        area: String, style: AreaTableStyle = .roomy, rows: [Row], selection: Binding<Row.ID?>,
        defaultSort: Sort,
        empty: AreaEmptyState, isEntry: @escaping (Row) -> Bool = { _ in true },
        onSort: @escaping (Sort) -> Void,
        onDelete: (() -> Void)? = nil, onOpen: @escaping (Row.ID) -> Void,
        @ViewBuilder menu: @escaping (Row.ID) -> RowMenu,
        @TableColumnBuilder<Row, Sort> columns: @escaping () -> Columns
    ) {
        let store = AreaTableStore(area: area)
        self.store = store
        self.rows = rows
        self.style = style
        self._selection = selection
        self.empty = empty
        self.isEntry = isEntry
        self.onSort = onSort
        self.onDelete = onDelete
        self.onOpen = onOpen
        self.menu = menu
        self.columns = columns
        self._sortOrder = State(initialValue: [store.load(.sort, as: Sort.self) ?? defaultSort])
        self._customization = State(
            initialValue: store.load(.columns, as: TableColumnCustomization<Row>.self)
                ?? TableColumnCustomization<Row>())
    }

    var body: some View {
        Table(
            rows, selection: $selection, sortOrder: $sortOrder, columnCustomization: $customization,
            columns: columns
        )
        .tableStyle(.inset(alternatesRowBackgrounds: style.alternatesRowBackgrounds))
        .tableRowHover(excluding: IndexSet(rows.indices.filter { !isEntry(rows[$0]) }))
        .tableContentColumnFit()
        .environment(\.areaTableStyle, style)
        .contextMenu(forSelectionType: Row.ID.self) { ids in
            // The menu acts on the row that was clicked, which may not be the selected one; over
            // empty space there is no menu.
            if let id = ids.first { menu(id) }
        } primaryAction: { ids in
            if let id = ids.first { onOpen(id) }
        }
        .onDeleteCommand(perform: onDelete)
        .overlay {
            if rows.isEmpty { empty }
        }
        .frame(minHeight: Self.minHeight)
        .onAppear { if let first = sortOrder.first { onSort(first) } }
        .onChange(of: sortOrder) {
            guard let first = sortOrder.first else { return }
            store.save(first, as: .sort)
            onSort(first)
        }
        .onChange(of: customization) { store.save(customization, as: .columns) }
    }
}

extension AreaTable where Key == AreaNoSortKey {
    /// A table none of whose columns sorts: the rows keep the order the area gives them.
    init(
        area: String, style: AreaTableStyle = .roomy, rows: [Row], selection: Binding<Row.ID?>,
        empty: AreaEmptyState, isEntry: @escaping (Row) -> Bool = { _ in true },
        onDelete: (() -> Void)? = nil, onOpen: @escaping (Row.ID) -> Void,
        @ViewBuilder menu: @escaping (Row.ID) -> RowMenu,
        @TableColumnBuilder<Row, AreaTableSort<Row, AreaNoSortKey>> columns:
            @escaping () -> Columns
    ) {
        self.init(
            area: area, style: style, rows: rows, selection: selection,
            defaultSort: AreaTableSort(key: .none), empty: empty, isEntry: isEntry,
            onSort: { _ in },
            onDelete: onDelete, onOpen: onOpen, menu: menu, columns: columns)
    }
}
