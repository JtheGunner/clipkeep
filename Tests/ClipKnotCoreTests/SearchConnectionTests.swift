import Foundation
import Testing

@testable import ClipKnotCore

/// The lookups of typing run on a second, read-only connection, so a long write (maintenance)
/// does not make them wait.
@Suite struct SearchConnectionTests {
    @Test func paletteSearchReturnsTheLastCommittedStateDuringAWrite() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        _ = try ContentStore(database: database).record(text: "docker compose up")
        let search = PaletteSearch(database: database)

        let during = try whileWriting("DELETE FROM contents", in: database) {
            try (search.rows(for: "docker").map(\.text), search.rows(for: "").map(\.text))
        }

        #expect(during.0 == ["docker compose up"])
        #expect(during.1 == ["docker compose up"])
        #expect(try search.rows(for: "docker").isEmpty)
    }

    @Test func pasteboardQueriesDoNotWaitForAWrite() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let copy = try ContentStore(database: database).record(text: "docker compose up")
        let pasteboards = PasteboardStore(database: database)
        let board = try pasteboards.create(name: "Work")
        try pasteboards.add(contentID: copy.contentID, to: board.id)
        try pasteboards.setShortcut("dc", contentID: copy.contentID, in: board.id)
        let search = PaletteSearch(database: database)

        let during = try whileWriting("DELETE FROM pasteboards", in: database) {
            try (search.rows(for: "@Work").map(\.text), search.rows(for: "dc").map(\.text))
        }

        #expect(during.0 == ["docker compose up"])
        #expect(during.1 == ["docker compose up"])
        #expect(try search.rows(for: "dc").isEmpty)
    }

    @Test func paletteSnippetSearchDoesNotWaitForAWrite() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = SnippetStore(database: database)
        _ = try store.add(
            text: "docker ps --all", language: .shell, origin: .manual, appName: nil)
        let search = SnippetPaletteSearch(store: store)

        let during = try whileWriting("DELETE FROM snippets", in: database) {
            try (search.rows(for: "docker").map(\.text), search.rows(for: "").map(\.text))
        }

        #expect(during.0 == ["docker ps --all"])
        #expect(during.1 == ["docker ps --all"])
        #expect(try search.rows(for: "docker").isEmpty)
    }

    @Test func paletteTemplateSearchDoesNotWaitForAWrite() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = TemplateStore(database: database)
        try store.add(name: "Greeting", body: "Hello {{name}}")
        let search = TemplatePaletteSearch(store: store)

        let during = try whileWriting("DELETE FROM templates", in: database) {
            try (search.rows(for: "hello").map(\.title), search.rows(for: "").map(\.title))
        }

        #expect(during.0 == ["Greeting"])
        #expect(during.1 == ["Greeting"])
        #expect(try search.rows(for: "hello").isEmpty)
    }

    @Test func clipboardListLookupsDoNotWaitForAWrite() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let copy = try ContentStore(database: database).record(
            text: "https://github.com/acme/api/pull/1")
        let search = SearchService(database: database, reads: .search)
        let browser = ClipboardBrowser(database: database, reads: .search)
        let token = try browser.changeToken()

        let during = try whileWriting("DELETE FROM contents", in: database) {
            let hits = try search.hits(ids: [copy.contentID]).count
            let currentToken = try browser.changeToken()
            let entities = try browser.entities(contentIDs: [copy.contentID]).count
            let choices = try browser.entityChoices().isEmpty
            let days = try browser.days().count
            _ = try browser.topics()
            return (
                hits: hits, token: currentToken, entities: entities, noChoices: choices, days: days
            )
        }

        #expect(during.hits == 1)
        #expect(during.token == token)
        #expect(during.entities == 1)
        #expect(!during.noChoices)
        #expect(during.days == 1)
        #expect(try browser.changeToken() != token)
        #expect(try browser.entityChoices().isEmpty)
    }

    @Test func theSearchConnectionRefusesToWrite() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()

        let error = #expect(throws: DatabaseError.self) {
            try database.read(from: .search) {
                try $0.execute("INSERT INTO settings VALUES ('a', 'b')")
            }
        }

        // SQLITE_READONLY, so the statement did run on a read-only connection.
        guard case .step(let code, _) = error else {
            Issue.record("Expected a step error, got \(String(describing: error))")
            return
        }
        #expect(code == 8)
        #expect(try settingCount(in: database, from: .writer) == 0)
    }

    @Test func theSearchConnectionSeesAWriteAsSoonAsItReturns() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()

        for count in 1...20 {
            try database.write {
                try $0.execute("INSERT INTO settings VALUES (?, '')", [.text("key\(count)")])
            }

            #expect(try settingCount(in: database, from: .search) == count)
        }
    }

    @Test func oneSearchReadSeesOneCommittedState() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let count = "SELECT count(*) FROM settings"

        let seen = try database.read(from: .search) { connection in
            let before = try connection.query(count) { $0.int(0) }
            let written = DispatchSemaphore(value: 0)
            Thread {
                do {
                    try database.write { try $0.execute("INSERT INTO settings VALUES ('a', 'b')") }
                } catch {
                    Issue.record(error)
                }
                written.signal()
            }.start()
            written.wait()
            return try before + connection.query(count) { $0.int(0) }
        }

        #expect(seen == [0, 0])
        #expect(try settingCount(in: database, from: .search) == 1)
    }

    @Test func searchingUsesTheWriterWhenNoSecondConnectionOpens() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        try database.write { try $0.execute("INSERT INTO settings VALUES ('a', 'b')") }
        // The open writer keeps its files; a new connection finds nothing at the path.
        try FileManager.default.moveItem(atPath: temp.path, toPath: temp.path + ".moved")

        #expect(try settingCount(in: database, from: .search) == 1)
        #expect(!FileManager.default.fileExists(atPath: temp.path))
    }

    @Test func closingWithASearchConnectionLeavesNoWriteAheadLog() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        do {
            let database = try temp.open()
            try database.write { try $0.execute("INSERT INTO settings VALUES ('a', 'b')") }
            #expect(try settingCount(in: database, from: .search) == 1)
        }

        #expect(!FileManager.default.fileExists(atPath: temp.path + "-wal"))
    }

    private func settingCount(in database: Database, from source: ReadConnection) throws -> Int {
        try database.read(from: source) {
            try $0.query("SELECT count(*) FROM settings") { Int($0.int(0)) }.first ?? 0
        }
    }

    /// Runs `check` while another thread holds a write transaction that has run `statement` and
    /// not yet committed. A check that waits for the write gets through after a few seconds and
    /// then sees the committed change, so it fails instead of hanging.
    private func whileWriting<T>(
        _ statement: String, in database: Database, check: () throws -> T
    ) throws -> T {
        let changed = DispatchSemaphore(value: 0)
        let checked = DispatchSemaphore(value: 0)
        let committed = DispatchSemaphore(value: 0)
        Thread {
            do {
                try database.write { connection in
                    try connection.execute(statement)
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
