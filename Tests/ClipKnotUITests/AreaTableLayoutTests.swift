import AppKit
import SwiftUI
import Testing

@testable import ClipKnotUI

private struct LayoutRow: Identifiable {
    let id: Int
}

private struct LayoutTable: View {
    @State var customization: TableColumnCustomization<LayoutRow>

    var body: some View {
        Table([LayoutRow(id: 1)], columnCustomization: $customization) {
            TableColumn("Inhalt") { _ in Text("content") }
                .width(min: 200, ideal: 340)
                .customizationID("content")
            TableColumn("Entität") { _ in Text("entity") }
                .width(.name)
                .customizationID("name")
            TableColumn("Kopiert") { _ in Text("date") }
                .width(.absoluteDate)
                .customizationID("date")
        }
        .tableStyle(.inset)
    }
}

/// Lays out a real table in a window that is never shown, to see how the system shares the width
/// between the columns.
@MainActor
@Suite("Area table layout")
struct AreaTableLayoutTests {
    @MainActor private struct HostedTable {
        let window: NSWindow
        let table: NSTableView

        init(
            width: CGFloat,
            customization: TableColumnCustomization<LayoutRow> = TableColumnCustomization()
        ) throws {
            window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: width, height: 300),
                styleMask: [.titled, .resizable], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            let content = NSHostingView(rootView: LayoutTable(customization: customization))
            window.contentView = content
            Self.layOut(window, width: width)
            table = try #require(Self.table(in: content))
        }

        func resize(to width: CGFloat) { Self.layOut(window, width: width) }

        var widths: [CGFloat] { table.tableColumns.map(\.width) }

        private static func layOut(_ window: NSWindow, width: CGFloat) {
            window.setContentSize(NSSize(width: width, height: 300))
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }

        private static func table(in view: NSView) -> NSTableView? {
            if let table = view as? NSTableView { return table }
            return view.subviews.lazy.compactMap { table(in: $0) }.first
        }
    }

    private let others = [AreaColumnWidth.name, .absoluteDate].map(\.bounds.min)

    @Test func shrinkingTheTableNarrowsOnlyTheContentColumn() throws {
        let hosted = try HostedTable(width: 900)
        hosted.resize(to: 700)
        let wide = hosted.widths
        hosted.resize(to: 600)
        let narrow = hosted.widths
        #expect(Array(wide.dropFirst()) == others)
        #expect(Array(narrow.dropFirst()) == others)
        #expect(narrow[0] < wide[0])
    }

    /// A layout stored while the presets still had smaller minimums needs no new storage key: its
    /// widths are applied, and one below a new minimum is raised to it. The window is narrow
    /// enough that a table without this layout shares the width differently.
    @Test func aStoredNarrowLayoutGetsTheNewMinimums() throws {
        let stored = """
            {"perColumnState":[
            {"base":{"explicit":{"_0":"name"}}},{"currentWidth":150,"visibility":{"automatic":{}}},
            {"base":{"explicit":{"_0":"date"}}},{"currentWidth":112,"visibility":{"automatic":{}}},
            {"base":{"explicit":{"_0":"content"}}},{"currentWidth":300,"visibility":{"automatic":{}}}
            ]}
            """
        let customization = try JSONDecoder().decode(
            TableColumnCustomization<LayoutRow>.self, from: Data(stored.utf8))
        let hosted = try HostedTable(width: 500, customization: customization)
        #expect(hosted.widths == [300, 150, AreaColumnWidth.absoluteDate.bounds.min])
    }
}
