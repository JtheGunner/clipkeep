import AppKit
import SwiftUI
import Testing

@testable import ClipKnotUI

private struct ResizeRow: Identifiable, Sendable {
    let id: Int
}

/// The column sets of two areas, with the widths their views declare.
private enum ColumnSet: CaseIterable {
    case notes, snippets

    var contentMinimum: CGFloat {
        switch self {
        case .notes: 160
        case .snippets: 200
        }
    }

    /// The columns shown next to the content column.
    var others: [AreaColumnWidth] {
        switch self {
        case .notes: [.state, .relativeDate, .absoluteDate, .actions]
        case .snippets: [.symbolCount, .shortLabel, .relativeDate, .total, .absoluteDate]
        }
    }
}

private struct ResizeTable: View {
    let set: ColumnSet
    let area: String
    var rowCount = 2

    var body: some View {
        switch set {
        case .notes: table { notesColumns }
        case .snippets: table { snippetColumns }
        }
    }

    private func table<Columns: TableColumnContent>(
        @TableColumnBuilder<ResizeRow, AreaTableSort<ResizeRow, AreaNoSortKey>> columns:
            @escaping () -> Columns
    ) -> some View
    where
        Columns.TableRowValue == ResizeRow,
        Columns.TableColumnSortComparator == AreaTableSort<ResizeRow, AreaNoSortKey>
    {
        AreaTable(
            area: area, rows: (0..<rowCount).map(ResizeRow.init), selection: .constant(nil),
            empty: AreaEmptyState(title: "Leer", systemImage: "tray", description: "Leer"),
            onOpen: { _ in }, menu: { _ in EmptyView() }, columns: columns)
    }

    @TableColumnBuilder<ResizeRow, AreaTableSort<ResizeRow, AreaNoSortKey>>
    private var notesColumns:
        some TableColumnContent<ResizeRow, AreaTableSort<ResizeRow, AreaNoSortKey>>
    {
        TableColumn("Notiz") { (_: ResizeRow) in
            AreaPrimaryCell(title: "Notiz", subtitle: "5 Zeichen")
        }
        .width(min: 160, ideal: 260)
        .disabledCustomizationBehavior(.visibility)
        .customizationID("title")
        TableColumn("Fenster") { (_: ResizeRow) in Text("Offen") }
            .width(.state)
            .customizationID("window")
        TableColumn("Geändert") { (_: ResizeRow) in Text("gestern") }
            .width(.relativeDate)
            .customizationID("updated")
        TableColumn("Angelegt") { (_: ResizeRow) in Text("gestern") }
            .width(.absoluteDate)
            .customizationID("created")
        TableColumn("") { (_: ResizeRow) in Text("") }
            .width(.actions)
            .disabledCustomizationBehavior(.all)
            .customizationID("actions")
    }

    @TableColumnBuilder<ResizeRow, AreaTableSort<ResizeRow, AreaNoSortKey>>
    private var snippetColumns:
        some TableColumnContent<ResizeRow, AreaTableSort<ResizeRow, AreaNoSortKey>>
    {
        TableColumn("Snippet") { (_: ResizeRow) in
            AreaPrimaryCell(leading: .tile("sw"), title: "let a = 1", subtitle: "Programm")
        }
        .width(min: 200, ideal: 340)
        .disabledCustomizationBehavior(.visibility)
        .customizationID("title")
        TableColumn("Varianten") { (_: ResizeRow) in Text("2") }
            .width(.symbolCount)
            .customizationID("variants")
        TableColumn("Sprache") { (_: ResizeRow) in Text("Swift") }
            .width(.shortLabel)
            .customizationID("language")
        TableColumn("Thema") { (_: ResizeRow) in Text("Programm") }
            .width(.name)
            .defaultVisibility(.hidden)
            .customizationID("topic")
        TableColumn("Zuletzt genutzt") { (_: ResizeRow) in Text("gestern") }
            .width(.relativeDate)
            .customizationID("lastUsed")
        TableColumn("Häufigkeit") { (_: ResizeRow) in Text("3×") }
            .width(.total)
            .customizationID("count")
        TableColumn("Angelegt") { (_: ResizeRow) in Text("gestern") }
            .width(.absoluteDate)
            .customizationID("created")
    }
}

/// The table as the main window holds it: in the list part of an area, next to a sidebar. The
/// system lays the scroll view of the table under that sidebar and insets its content, so the view
/// is wider than what can be seen of it.
private struct HostedRoot: View {
    var table: ResizeTable
    let hasSidebar: Bool
    var sidebarWidth = HostedRoot.sidebarWidth

    static let sidebarWidth: CGFloat = 200

    var body: some View {
        if hasSidebar {
            NavigationSplitView {
                List { Text("Notizen") }
                    .navigationSplitViewColumnWidth(sidebarWidth)
            } detail: {
                AreaListDetail(area: table.area) {
                    table
                } detail: {
                    Text("Detail")
                }
            }
        } else {
            table
        }
    }
}

/// An area table in a window that is never shown. It reads and writes its column layout in the
/// defaults of the test process under its own area name, as the app does.
@MainActor private struct HostedAreaTable {
    let window: NSWindow
    let host: NSHostingView<HostedRoot>
    let table: NSTableView

    init(set: ColumnSet, area: String, width: CGFloat, hasSidebar: Bool = false) async throws {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 300),
            styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        host = NSHostingView(
            rootView: HostedRoot(
                table: ResizeTable(set: set, area: area), hasSidebar: hasSidebar))
        host.sizingOptions = []
        window.contentView = host
        try await Self.layOut(window, width: width)
        table = try #require(Self.table(in: host))
    }

    func resize(to width: CGFloat) async throws { try await Self.layOut(window, width: width) }

    /// Changes the width of a column as dragging its header edge does.
    func setWidth(_ width: CGFloat, ofColumn index: Int) async throws {
        table.tableColumns[index].width = width
        try await settle()
    }

    /// Shows or hides a column by choosing it in the menu of the table header.
    func toggleColumn(titled title: String) async throws {
        let header = try #require(table.headerView)
        let rightClick = try #require(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: header.convert(NSPoint.zero, to: nil),
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try #require(header.menu(for: rightClick))
        menu.performActionForItem(at: try #require(menu.items.firstIndex { $0.title == title }))
        try await settle()
    }

    func show(rowCount: Int) async throws {
        host.rootView.table.rowCount = rowCount
        try await settle()
    }

    func setSidebarWidth(_ width: CGFloat) async throws {
        host.rootView.sidebarWidth = width
        try await settle()
    }

    private func settle() async throws {
        try await Self.layOut(window, width: window.contentLayoutRect.width)
    }

    /// The width of the part of the scroll view that no sidebar covers.
    var visibleWidth: CGFloat {
        guard let clip = table.enclosingScrollView?.contentView else { return 0 }
        return clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right
    }

    var coveredWidth: CGFloat { table.enclosingScrollView?.contentView.contentInsets.left ?? 0 }

    private var shown: [Int] {
        table.tableColumns.indices.filter { !table.tableColumns[$0].isHidden }
    }

    var contentWidth: CGFloat { table.tableColumns[0].width }

    var otherWidths: [CGFloat] { shown.dropFirst().map { table.tableColumns[$0].width } }

    /// Where the columns end, with the same inset after the last one as before the first.
    var usedWidth: CGFloat {
        table.rect(ofColumn: shown.last!).maxX + table.rect(ofColumn: shown.first!).minX
    }

    private static func layOut(_ window: NSWindow, width: CGFloat) async throws {
        window.setContentSize(NSSize(width: width, height: 300))
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        window.layoutIfNeeded()
    }

    /// The area table, not the list of the sidebar, which has one column only.
    private static func table(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView, table.tableColumns.count > 1 { return table }
        return view.subviews.lazy.compactMap { table(in: $0) }.first
    }
}

@MainActor
@Suite("Area table resizing", .serialized)
struct AreaTableResizeTests {
    private func withArea(_ body: @MainActor (String) async throws -> Void) async throws {
        let area = "resizeTests-\(UUID().uuidString)"
        defer {
            for setting in [AreaTableStore.Setting.sort, .columns] {
                UserDefaults.standard.removeObject(forKey: "areaTable.\(area).\(setting.rawValue)")
            }
        }
        try await body(area)
    }

    /// The content column takes what the others leave, so all columns are in sight. Where that
    /// would take it below its minimum, every column is at its minimum.
    private func expectFitted(
        _ hosted: HostedAreaTable, set: ColumnSet,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let minimums = set.others.map(\.bounds.min)
        #expect(
            zip(hosted.otherWidths, minimums).allSatisfy { $0 >= $1 },
            sourceLocation: sourceLocation)
        if hosted.contentWidth > set.contentMinimum {
            #expect(hosted.usedWidth == hosted.visibleWidth, sourceLocation: sourceLocation)
        } else {
            #expect(hosted.contentWidth == set.contentMinimum, sourceLocation: sourceLocation)
            #expect(hosted.usedWidth >= hosted.visibleWidth, sourceLocation: sourceLocation)
            if hosted.usedWidth > hosted.visibleWidth {
                #expect(hosted.otherWidths == minimums, sourceLocation: sourceLocation)
            }
        }
    }

    @Test(arguments: ColumnSet.allCases)
    private func onlyTheContentColumnFollowsTheWidth(set: ColumnSet) async throws {
        try await withArea { area in
            let hosted = try await HostedAreaTable(set: set, area: area, width: 800)
            for width: CGFloat in [1200, 1000, 900, 760, 560, 1200, 560] {
                let before = hosted.otherWidths
                try await hosted.resize(to: width)
                expectFitted(hosted, set: set)
                if hosted.contentWidth > set.contentMinimum {
                    #expect(hosted.otherWidths == before)
                }
            }
        }
    }

    /// The table of an area is built anew when the area is opened again, with the widths stored
    /// while the window was wide.
    @Test(arguments: ColumnSet.allCases)
    private func aLayoutStoredInAWideWindowStillShrinks(set: ColumnSet) async throws {
        try await withArea { area in
            let wide = try await HostedAreaTable(set: set, area: area, width: 1200)
            try await wide.resize(to: 1300)
            wide.window.contentView = nil

            let hosted = try await HostedAreaTable(set: set, area: area, width: 900)
            expectFitted(hosted, set: set)
            try await hosted.resize(to: 760)
            expectFitted(hosted, set: set)
            try await hosted.resize(to: 560)
            expectFitted(hosted, set: set)
        }
    }

    @Test(arguments: ColumnSet.allCases)
    private func aStoredContentWidthBeyondTheWindowIsNarrowed(set: ColumnSet) async throws {
        try await withArea { area in
            let stored = """
                {"perColumnState":[{"base":{"explicit":{"_0":"title"}}},
                {"currentWidth":690,"visibility":{"automatic":{}}}]}
                """
            UserDefaults.standard.set(
                Data(stored.utf8),
                forKey: "areaTable.\(area).\(AreaTableStore.Setting.columns.rawValue)")
            let hosted = try await HostedAreaTable(set: set, area: area, width: 900)
            expectFitted(hosted, set: set)
            try await hosted.show(rowCount: 3)
            expectFitted(hosted, set: set)
            try await hosted.resize(to: 760)
            expectFitted(hosted, set: set)
        }
    }

    /// In the main window only the part next to the sidebar can be seen; the columns have to fit
    /// into that, also with widths stored while the window was wide. Only from macOS 26 on does
    /// the table lie under the sidebar.
    @available(macOS 26, *)
    @Test(arguments: ColumnSet.allCases)
    private func theColumnsFitNextToTheSidebar(set: ColumnSet) async throws {
        try await withArea { area in
            let hosted = try await HostedAreaTable(
                set: set, area: area, width: 1400, hasSidebar: true)
            #expect(hosted.coveredWidth >= HostedRoot.sidebarWidth)
            expectFitted(hosted, set: set)
            for width: CGFloat in [1100, 900, 760, 1400] {
                try await hosted.resize(to: width)
                expectFitted(hosted, set: set)
            }
            hosted.window.contentView = nil

            let reopened = try await HostedAreaTable(
                set: set, area: area, width: 900, hasSidebar: true)
            expectFitted(reopened, set: set)
        }
    }

    /// Dragging the sidebar changes what is covered, not the size of the scroll view.
    @available(macOS 26, *)
    @Test func aWiderSidebarNarrowsTheContentColumn() async throws {
        try await withArea { area in
            let hosted = try await HostedAreaTable(
                set: .notes, area: area, width: 1200, hasSidebar: true)
            let covered = hosted.coveredWidth
            try await hosted.setSidebarWidth(280)
            #expect(hosted.coveredWidth > covered)
            expectFitted(hosted, set: .notes)
        }
    }

    @Test func aColumnResizedByHandKeepsItsWidth() async throws {
        try await withArea { area in
            let hosted = try await HostedAreaTable(set: .notes, area: area, width: 1000)

            try await hosted.setWidth(500, ofColumn: 0)
            #expect(hosted.contentWidth == 500)
            try await hosted.show(rowCount: 3)
            #expect(hosted.contentWidth == 500)

            try await hosted.setWidth(128, ofColumn: 2)
            try await hosted.resize(to: 900)
            expectFitted(hosted, set: .notes)
            #expect(hosted.otherWidths[1] == 128)
        }
    }

    /// The topic column of the snippets is hidden until the user picks it in the header menu.
    @Test func aShownOrHiddenColumnIsFittedAtOnce() async throws {
        try await withArea { area in
            let hosted = try await HostedAreaTable(set: .snippets, area: area, width: 1200)
            let before = hosted.contentWidth

            try await hosted.toggleColumn(titled: "Thema")
            #expect(!hosted.table.tableColumns[3].isHidden)
            #expect(hosted.usedWidth == hosted.visibleWidth)
            #expect(hosted.contentWidth < before)

            try await hosted.toggleColumn(titled: "Thema")
            #expect(hosted.table.tableColumns[3].isHidden)
            #expect(hosted.usedWidth == hosted.visibleWidth)
            #expect(hosted.contentWidth == before)

            try await hosted.toggleColumn(titled: "Varianten")
            #expect(hosted.table.tableColumns[1].isHidden)
            #expect(hosted.usedWidth == hosted.visibleWidth)
            #expect(hosted.contentWidth > before)
        }
    }

    /// The content column is told apart by its missing maximum, not by its place.
    @Test func aMovedContentColumnStillTakesTheDifference() async throws {
        try await withArea { area in
            let hosted = try await HostedAreaTable(set: .notes, area: area, width: 1000)
            hosted.table.moveColumn(0, toColumn: 1)
            let content = hosted.table.tableColumns[1]
            let other = hosted.table.tableColumns[0].width
            let before = content.width
            try await hosted.resize(to: 900)
            #expect(content.width == before - 100)
            #expect(hosted.table.tableColumns[0].width == other)
        }
    }
}
