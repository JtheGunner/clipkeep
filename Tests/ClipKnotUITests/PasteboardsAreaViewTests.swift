import AppKit
import ClipKnotCore
import SwiftUI
import Testing

@testable import ClipKnotUI

/// The area alone, or next to a sidebar of the default width as the main window holds it.
private struct HostedRoot: View {
    let model: PasteboardsModel
    let hasSidebar: Bool

    var body: some View {
        if hasSidebar {
            NavigationSplitView {
                List { Text("Pasteboards") }
                    .navigationSplitViewColumnWidth(200)
            } detail: {
                PasteboardsAreaView(model: model)
            }
        } else {
            PasteboardsAreaView(model: model)
        }
    }
}

/// The pasteboards area in a window that is never shown, with one pasteboard holding one entry.
@MainActor private struct HostedPasteboardsArea {
    let model: PasteboardsModel
    let contentID: Int64
    let window: NSWindow
    let entries: NSTableView

    init(width: CGFloat = 900, hasSidebar: Bool = false) async throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("PasteboardsAreaViewTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        let store = PasteboardStore(database: database)
        let board = try store.create(name: "Alpha")
        contentID = try ContentStore(database: database).record(text: "eins").contentID
        try store.add(contentID: contentID, to: board.id)
        model = PasteboardsModel(store: store)

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 520),
            styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: HostedRoot(model: model, hasSidebar: hasSidebar))
        host.sizingOptions = []
        window.contentView = host
        window.setContentSize(NSSize(width: width, height: 520))
        try await Self.settle(window)
        // The pasteboard table is on top, the entry table below it.
        entries = try #require(
            Self.tables(in: host).first { table in
                table.tableColumns.contains { $0.title == "Inhalt" }
            })
    }

    /// The width of the part of the entry table that no sidebar covers.
    var visibleWidth: CGFloat {
        guard let clip = entries.enclosingScrollView?.contentView else { return 0 }
        return clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right
    }

    /// Where the columns end, with the same inset after the last one as before the first.
    var usedWidth: CGFloat {
        entries.rect(ofColumn: entries.numberOfColumns - 1).maxX + entries.rect(ofColumn: 0).minX
    }

    static func settle(_ window: NSWindow) async throws {
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        window.layoutIfNeeded()
    }

    private static func tables(in view: NSView) -> [NSTableView] {
        if let table = view as? NSTableView { return [table] }
        return view.subviews.flatMap { tables(in: $0) }
    }
}

@MainActor
@Suite("Pasteboards area", .serialized)
struct PasteboardsAreaViewTests {
    @Test func theEntryTableEndsWithAColumnForTheRowActions() async throws {
        let area = try await HostedPasteboardsArea()
        let last = try #require(area.entries.tableColumns.last)
        #expect(last.title == "")
        #expect(last.width == AreaColumnWidth.rowAction.bounds.ideal)
    }

    /// At the minimum width of the main window every column of the entry table, and so the remove
    /// button, is in sight. Only from macOS 26 on does the table lie under the sidebar.
    @available(macOS 26, *)
    @Test func theEntryTableFitsTheNarrowestMainWindow() async throws {
        let area = try await HostedPasteboardsArea(width: 760, hasSidebar: true)
        #expect(area.entries.tableColumns.allSatisfy { !$0.isHidden })
        #expect(area.usedWidth <= area.visibleWidth)
    }

    @Test func theDeleteKeyRemovesTheSelectedEntry() async throws {
        let area = try await HostedPasteboardsArea()
        #expect(area.window.makeFirstResponder(area.entries))
        area.entries.selectRowIndexes([0], byExtendingSelection: false)
        try await HostedPasteboardsArea.settle(area.window)
        #expect(area.model.selectedEntryID == area.contentID)

        let delete = String(UnicodeScalar(NSDeleteCharacter)!)
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: area.window.windowNumber, context: nil, characters: delete,
                charactersIgnoringModifiers: delete, isARepeat: false, keyCode: 51))
        area.entries.keyDown(with: event)
        try await HostedPasteboardsArea.settle(area.window)

        #expect(area.model.entries.isEmpty)
    }
}
