import AppKit
import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

/// The clipboard area in a window that is never shown, with two copied texts.
@MainActor private struct HostedClipboardArea {
    let model: ClipboardModel
    let window: HostedAreaWindow

    init() async throws {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardAreaViewTests-\(UUID().uuidString).db").path
        let database = try Database(path: path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        let store = ContentStore(database: database)
        let start = Date().addingTimeInterval(-3_600)
        for (index, text) in ["eins", "zwei"].enumerated() {
            try store.record(
                text: text, copiedAt: start.addingTimeInterval(Double(index) * 60),
                context: CopyContext())
        }
        let pasteboard = NSPasteboard(
            name: NSPasteboard.Name("clipboard-view-test-\(UUID().uuidString)"))
        model = ClipboardModel(
            database: database,
            services: ClipboardServices(
                notes: NoteStore(database: database), loadImage: { _ in nil },
                loadFlavours: { _ in [:] },
                copyWriter: OwnCopyWriter(pasteboard: pasteboard)),
            thumbnails: ThumbnailCache())
        window = try await HostedAreaWindow(ClipboardAreaView(model: model))
    }

    var titles: [String] { model.rows.map(\.row.title) }
}

@MainActor
@Suite("Clipboard area", .serialized)
struct ClipboardAreaViewTests {
    /// The first row of the list is the day header, so the entries start at row 1.
    @Test func theDeleteKeyRemovesTheSelectedEntryAndUndoRestoresIt() async throws {
        let area = try await HostedClipboardArea()
        try await area.window.selectListRow(1)
        #expect(area.model.selectedRow?.row.title == "zwei")

        try await area.window.pressBackspace()

        #expect(area.titles == ["eins"])
        #expect(area.window.requestedDialogs == 0)
        area.model.undoDelete()
        #expect(area.titles == ["zwei", "eins"])
    }

    @Test func aHeldDeleteKeyRemovesOneEntryOnly() async throws {
        let area = try await HostedClipboardArea()
        try await area.window.selectListRow(1)

        try await area.window.pressBackspace()
        try await area.window.pressBackspace(isRepeat: true)
        try await area.window.pressBackspace(isRepeat: true)

        #expect(area.titles == ["eins"])
        #expect(area.model.selectedRowID == nil)
    }

    @Test func theDeleteKeyDoesNothingWithoutASelection() async throws {
        let area = try await HostedClipboardArea()
        try await area.window.focusList()

        try await area.window.pressBackspace()

        #expect(area.titles == ["zwei", "eins"])
        #expect(area.model.lastDeletedID == nil)
    }
}
