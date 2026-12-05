import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

/// Typing in the clipboard area must not wait for a long write such as maintenance.
@MainActor
@Suite struct ClipboardModelSearchTests {
    @Test func typingAndPollingDoNotWaitForAWrite() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClipboardModelSearchTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try Database(
            path: directory.appendingPathComponent("db").path, key: Data(repeating: 7, count: 32))
        try Schema.migrator.migrate(database)
        _ = try ContentStore(database: database).record(
            text: "https://github.com/acme/api/pull/1")
        let model = ClipboardModel(database: database, thumbnails: ThumbnailCache())
        model.open()

        let changed = DispatchSemaphore(value: 0)
        let checked = DispatchSemaphore(value: 0)
        let committed = DispatchSemaphore(value: 0)
        Thread {
            do {
                try database.write { connection in
                    try connection.execute("DELETE FROM contents")
                    changed.signal()
                    // A model that waits for this write gets through after a few seconds and
                    // sees the deletion, so the test fails instead of hanging.
                    _ = checked.wait(timeout: .now() + 3)
                }
            } catch {
                Issue.record(error)
                changed.signal()
            }
            committed.signal()
        }.start()
        changed.wait()

        model.setQuery("github")
        let typed = model.rows.map(\.row)
        model.setQuery("")
        let reloaded = model.refreshIfChanged()
        checked.signal()
        committed.wait()

        #expect(typed.count == 1)
        #expect(typed.first?.entity != nil)
        #expect(!reloaded)
        #expect(model.refreshIfChanged())
        #expect(model.rows.isEmpty)
    }
}
