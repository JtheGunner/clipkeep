import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

/// Typing in the clipboard area and loading its list must not wait for a long write such as
/// maintenance.
@MainActor
@Suite struct ClipboardModelSearchTests {
    @Test func typingAndPollingDoNotWaitForAWrite() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try openDatabase(in: directory)
        _ = try ContentStore(database: database).record(
            text: "https://github.com/acme/api/pull/1")
        let model = ClipboardModel(database: database, thumbnails: ThumbnailCache())
        model.open()

        let during = try whileWriting("DELETE FROM contents", in: database) {
            model.setQuery("github")
            let typed = model.rows.map(\.row)
            model.setQuery("")
            return (typed: typed, reloaded: model.refreshIfChanged())
        }

        #expect(during.typed.count == 1)
        #expect(during.typed.first?.entity != nil)
        #expect(!during.reloaded)
        #expect(model.refreshIfChanged())
        #expect(model.rows.isEmpty)
    }

    @Test func reloadingAndOpeningTheListDoNotWaitForAWrite() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try openDatabase(in: directory)
        let store = ContentStore(database: database)
        _ = try store.record(text: "first")
        let model = ClipboardModel(database: database, thumbnails: ThumbnailCache())
        model.open()
        // Committed after the model loaded, so the next poll sees a changed token.
        _ = try store.record(text: "second")
        _ = try PasteboardStore(database: database).create(name: "Work")

        let during = try whileWriting(
            "DELETE FROM contents; DELETE FROM pasteboards", in: database
        ) {
            let reloaded = model.refreshIfChanged()
            let refreshed = (rows: model.rows.count, boards: model.pasteboardChoices.map(\.name))
            model.open()
            let opened = (rows: model.rows.count, boards: model.pasteboardChoices.map(\.name))
            return (reloaded: reloaded, refreshed: refreshed, opened: opened)
        }

        #expect(during.reloaded)
        #expect(during.refreshed.rows == 2)
        #expect(during.refreshed.boards == ["Work"])
        #expect(during.opened.rows == 2)
        #expect(during.opened.boards == ["Work"])
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardModelSearchTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func openDatabase(in directory: URL) throws -> Database {
        let database = try Database(
            path: directory.appendingPathComponent("db").path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        return database
    }

    /// Runs `check` while another thread holds a write transaction that has run `statements`,
    /// separated by semicolons, and not yet committed. A check that waits for the write gets
    /// through after a few seconds and then sees the committed change, so it fails instead of
    /// hanging.
    private func whileWriting<T>(
        _ statements: String, in database: Database, check: () throws -> T
    ) throws -> T {
        let changed = DispatchSemaphore(value: 0)
        let checked = DispatchSemaphore(value: 0)
        let committed = DispatchSemaphore(value: 0)
        Thread {
            do {
                try database.write { connection in
                    for statement in statements.split(separator: ";") {
                        try connection.execute(String(statement))
                    }
                    changed.signal()
                    _ = checked.wait(timeout: .now() + 3)
                }
            } catch {
                Issue.record(error)
                changed.signal()
            }
            committed.signal()
        }.start()
        changed.wait()
        defer {
            checked.signal()
            committed.wait()
        }
        return try check()
    }
}
