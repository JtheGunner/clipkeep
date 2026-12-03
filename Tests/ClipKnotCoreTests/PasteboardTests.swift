import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct PasteboardTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let contents: ContentStore
        let pasteboards: PasteboardStore

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            contents = ContentStore(database: database)
            pasteboards = PasteboardStore(database: database)
        }

        func record(_ text: String, at date: Date) throws -> Int64 {
            try contents.record(text: text, copiedAt: date).contentID
        }
    }

    // MARK: - Schema migration

    @Test func theMigrationCreatesThePasteboardTables() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()

        let tables = try database.read {
            try $0.query("SELECT name FROM sqlite_master WHERE type = 'table'") { $0.text(0) }
        }

        #expect(tables.contains("pasteboards"))
        #expect(tables.contains("pasteboard_items"))
    }

    @Test func migratingAnOlderDatabaseKeepsItsContentsAndAddsThePasteboards() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open(migrated: false)
        let older = Schema.migrations.filter { $0.version < 15 }
        try Migrator(migrations: older).migrate(database)
        // Written with plain SQL: the content store already expects the newest schema.
        try database.write {
            try $0.execute(
                "INSERT INTO contents (hash, normalized_hash, text, kind, first_seen_at) "
                    + "VALUES ('kept', 'kept', 'kept note', 'text', 0)")
        }
        let keptID = try #require(
            try database.read { try $0.query("SELECT id FROM contents") { $0.int(0) } }.first)

        try Schema.migrator.migrate(database)

        let board = try PasteboardStore(database: database).create(name: "Work", now: now)
        try PasteboardStore(database: database).add(contentID: keptID, to: board.id)
        #expect(
            try PasteboardStore(database: database).entries(in: board.id).map(\.text) == [
                "kept note"
            ])
    }

    // MARK: - Pasteboards

    @Test func createRenameAndListAreAlphabetical() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let zeta = try fixture.pasteboards.create(name: "  Zeta ", now: now)
        let alpha = try fixture.pasteboards.create(name: "alpha", now: now)

        #expect(zeta.name == "Zeta")
        #expect(try fixture.pasteboards.list().map(\.name) == ["alpha", "Zeta"])

        try fixture.pasteboards.rename(id: zeta.id, to: "Beta")
        #expect(try fixture.pasteboards.list().map(\.name) == ["alpha", "Beta"])
        #expect(try fixture.pasteboards.list().first?.id == alpha.id)
    }

    @Test func namesMustBeNonEmptyAndUniqueIgnoringCase() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let work = try fixture.pasteboards.create(name: "Work")
        let home = try fixture.pasteboards.create(name: "Home")

        #expect(throws: PasteboardError.emptyName) { try fixture.pasteboards.create(name: "   ") }
        #expect(throws: PasteboardError.nameTaken("WORK")) {
            try fixture.pasteboards.create(name: "WORK")
        }
        #expect(throws: PasteboardError.nameTaken("work")) {
            try fixture.pasteboards.rename(id: home.id, to: "work")
        }
        // Renaming to a different case of its own name is allowed.
        try fixture.pasteboards.rename(id: work.id, to: "WORK")
        #expect(try fixture.pasteboards.list().map(\.name) == ["Home", "WORK"])
    }

    @Test func unknownPasteboardsAreReported() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try fixture.record("text", at: now)

        #expect(throws: PasteboardError.notFound) {
            try fixture.pasteboards.rename(id: 99, to: "x")
        }
        #expect(throws: PasteboardError.notFound) { try fixture.pasteboards.delete(id: 99) }
        #expect(throws: PasteboardError.notFound) {
            try fixture.pasteboards.add(contentID: id, to: 99)
        }
    }

    // MARK: - Assignment

    @Test func addAndRemoveEntries() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let first = try fixture.record("first entry", at: now)
        let second = try fixture.record("second entry", at: now)

        try fixture.pasteboards.add(contentID: first, to: board.id, now: now)
        try fixture.pasteboards.add(contentID: second, to: board.id, now: now.addingTimeInterval(5))
        try fixture.pasteboards.add(contentID: first, to: board.id, now: now.addingTimeInterval(9))

        #expect(try fixture.pasteboards.entries(in: board.id).map(\.contentID) == [second, first])
        #expect(try fixture.pasteboards.list().first?.entryCount == 2)
        #expect(try fixture.pasteboards.pasteboardIDs(containing: first) == [board.id])

        try fixture.pasteboards.remove(contentID: first, from: board.id)

        #expect(try fixture.pasteboards.entries(in: board.id).map(\.contentID) == [second])
        // The entry itself is still in the clipboard history.
        #expect(
            try fixture.database.read {
                try $0.query("SELECT count(*) FROM contents WHERE id = ?", [.int(first)]) {
                    $0.int(0)
                }
            } == [1])
    }

    @Test func anEntryCanBeInSeveralPasteboards() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let beta = try fixture.pasteboards.create(name: "Beta")
        let alpha = try fixture.pasteboards.create(name: "Alpha")
        let id = try fixture.record("shared entry", at: now)

        try fixture.pasteboards.add(contentID: id, to: beta.id)
        try fixture.pasteboards.add(contentID: id, to: alpha.id)

        #expect(try fixture.pasteboards.pasteboardIDs(containing: id) == [alpha.id, beta.id])
    }

    @Test func aMissingEntryCannotBeAdded() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")

        #expect(throws: PasteboardError.notFound) {
            try fixture.pasteboards.add(contentID: 12345, to: board.id)
        }
    }

    // MARK: - Deleting

    @Test func deletingAPasteboardKeepsItsEntriesInTheClipboard() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let id = try fixture.record("stays in history", at: now)
        try fixture.pasteboards.add(contentID: id, to: board.id)
        try fixture.pasteboards.setShortcut("keep", contentID: id, in: board.id)

        try fixture.pasteboards.delete(id: board.id)

        #expect(try fixture.pasteboards.list().isEmpty)
        #expect(try fixture.pasteboards.entry(forShortcut: "keep") == nil)
        let rows = try fixture.database.read {
            try $0.query("SELECT count(*) FROM pasteboard_items") { $0.int(0) }
        }
        #expect(rows == [0])
        let hits = try SearchService(database: fixture.database).search("stays in history")
        #expect(hits.map(\.contentID) == [id])
    }

    @Test func removingAnEntryFromTheClipboardRemovesItFromThePasteboard() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let id = try fixture.record("temporary", at: now)
        try fixture.pasteboards.add(contentID: id, to: board.id)

        try fixture.database.write {
            try $0.execute("DELETE FROM contents WHERE id = ?", [.int(id)])
        }

        #expect(try fixture.pasteboards.entries(in: board.id).isEmpty)
    }

    @Test func deletedEntriesAreHiddenFromThePasteboardUntilRestored() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let id = try fixture.record("soft deleted", at: now)
        try fixture.pasteboards.add(contentID: id, to: board.id)
        let actions = ItemActions(database: fixture.database)

        try actions.delete(contentID: id, now: now)
        #expect(try fixture.pasteboards.entries(in: board.id).isEmpty)
        #expect(try fixture.pasteboards.list().first?.entryCount == 0)

        try actions.restore(contentID: id, now: now)
        #expect(try fixture.pasteboards.entries(in: board.id).map(\.contentID) == [id])
    }

    // MARK: - Never cleaned up automatically

    @Test func retentionNeverRemovesPasteboardEntries() throws {
        let configuration = RankingConfiguration(policy: TierPolicy(archiveRetentionDays: 100))
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database, ranking: configuration)
        let old = now.addingTimeInterval(-900 * 86_400)
        let grouped = try store.record(text: "old but grouped", copiedAt: old).contentID
        let loose = try store.record(text: "old and loose", copiedAt: old).contentID
        let pasteboards = PasteboardStore(database: database)
        let board = try pasteboards.create(name: "Keep")
        try pasteboards.add(contentID: grouped, to: board.id)

        let removed = try RankingService(database: database, configuration: configuration)
            .applyRetention(now: now)

        #expect(removed == 1)
        #expect(try pasteboards.entries(in: board.id).map(\.contentID) == [grouped])
        let remaining = try database.read {
            try $0.query("SELECT id FROM contents") { $0.int(0) }
        }
        #expect(remaining == [grouped])
        #expect(!remaining.contains(loose))
    }

    @Test func theChosenRetentionPeriodNeverDeletesPasteboardEntries() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let old = now.addingTimeInterval(-400 * 86_400)
        let grouped = try store.record(text: "old but grouped", copiedAt: old).contentID
        _ = try store.record(text: "old and loose", copiedAt: old)
        let pasteboards = PasteboardStore(database: database)
        let board = try pasteboards.create(name: "Keep")
        try pasteboards.add(contentID: grouped, to: board.id)
        let ranking = RankingService(database: database)

        #expect(try ranking.countExpired(olderThanDays: 30, now: now) == 1)
        #expect(try ranking.deleteExpired(olderThanDays: 30, now: now) == 1)
        #expect(try pasteboards.entries(in: board.id).map(\.contentID) == [grouped])
    }

    @Test func purgingDeletedItemsSkipsPasteboardEntries() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Keep")
        let grouped = try fixture.record("deleted but grouped", at: now)
        let loose = try fixture.record("deleted and loose", at: now)
        try fixture.pasteboards.add(contentID: grouped, to: board.id)
        let actions = ItemActions(database: fixture.database)
        try actions.delete(contentID: grouped, now: now)
        try actions.delete(contentID: loose, now: now)

        let purged = try actions.purgeDeleted(
            olderThanDays: 30, now: now.addingTimeInterval(31 * 86_400))

        #expect(purged == 1)
        let remaining = try fixture.database.read {
            try $0.query("SELECT id FROM contents") { $0.int(0) }
        }
        #expect(remaining == [grouped])
    }

    // MARK: - Shortcuts

    @Test func shortcutsAreStoredLowercaseAndFindTheEntry() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let id = try fixture.record("kubectl get pods", at: now)
        try fixture.pasteboards.add(contentID: id, to: board.id)

        try fixture.pasteboards.setShortcut(" Pods ", contentID: id, in: board.id)

        let entry = try #require(try fixture.pasteboards.entry(forShortcut: "PODS"))
        #expect(entry.contentID == id)
        #expect(entry.shortcut == "pods")
        #expect(entry.pasteboardID == board.id)

        try fixture.pasteboards.setShortcut(nil, contentID: id, in: board.id)
        #expect(try fixture.pasteboards.entry(forShortcut: "pods") == nil)
    }

    @Test func aShortcutOfAnotherEntryIsReportedAsAConflict() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let work = try fixture.pasteboards.create(name: "Work")
        let home = try fixture.pasteboards.create(name: "Home")
        let first = try fixture.record("first", at: now)
        let second = try fixture.record("second", at: now)
        try fixture.pasteboards.add(contentID: first, to: work.id)
        try fixture.pasteboards.add(contentID: second, to: home.id)
        try fixture.pasteboards.setShortcut("go", contentID: first, in: work.id)

        #expect(throws: PasteboardError.shortcutTaken(shortcut: "go", pasteboardName: "Work")) {
            try fixture.pasteboards.setShortcut("GO", contentID: second, in: home.id)
        }
        // The same entry may set its own shortcut again.
        try fixture.pasteboards.setShortcut("go", contentID: first, in: work.id)
        #expect(try fixture.pasteboards.entry(forShortcut: "go")?.contentID == first)
        // Clearing frees the shortcut.
        try fixture.pasteboards.setShortcut(nil, contentID: first, in: work.id)
        try fixture.pasteboards.setShortcut("go", contentID: second, in: home.id)
        #expect(try fixture.pasteboards.entry(forShortcut: "go")?.contentID == second)
    }

    @Test(arguments: ["", "   ", "two words", "semi;colon", String(repeating: "a", count: 33)])
    func invalidShortcutsAreRefused(shortcut: String) throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let id = try fixture.record("entry", at: now)
        try fixture.pasteboards.add(contentID: id, to: board.id)

        #expect(throws: PasteboardError.invalidShortcut) {
            try fixture.pasteboards.setShortcut(shortcut, contentID: id, in: board.id)
        }
    }

    @Test func aShortcutNeedsMembership() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let id = try fixture.record("not added", at: now)

        #expect(throws: PasteboardError.entryNotInPasteboard) {
            try fixture.pasteboards.setShortcut("x1", contentID: id, in: board.id)
        }
    }

    @Test func removingAnEntryFreesItsShortcut() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let id = try fixture.record("entry", at: now)
        try fixture.pasteboards.add(contentID: id, to: board.id)
        try fixture.pasteboards.setShortcut("zz", contentID: id, in: board.id)

        try fixture.pasteboards.remove(contentID: id, from: board.id)

        #expect(try fixture.pasteboards.entry(forShortcut: "zz") == nil)
    }

    // MARK: - Palette and filter

    @Test func pinnedEntriesComeFirstOnlyWhenSearchingThePalette() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let old = try fixture.record("deploy notes old", at: now.addingTimeInterval(-3_600))
        let new = try fixture.record("deploy notes new", at: now)
        try ItemActions(database: fixture.database).setPinned(true, contentID: old, now: now)

        let listing = try PaletteSearch(database: fixture.database).rows(for: "", now: now)
        let searching = try PaletteSearch(database: fixture.database).rows(for: "deploy", now: now)

        #expect(listing.map(\.contentID) == [new, old])
        #expect(listing.last?.subtitle.hasPrefix("angeheftet") == true)
        #expect(searching.first?.contentID == old)
        #expect(searching.first?.isPinned == true)
    }

    @Test func aNamedPasteboardWithoutWordsStillListsPinnedEntriesFirst() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let old = try fixture.record("deploy notes old", at: now.addingTimeInterval(-3_600))
        let new = try fixture.record("deploy notes new", at: now)
        try fixture.pasteboards.add(contentID: old, to: board.id)
        try fixture.pasteboards.add(contentID: new, to: board.id)
        try ItemActions(database: fixture.database).setPinned(true, contentID: old, now: now)

        let rows = try PaletteSearch(database: fixture.database).rows(for: "@Work", now: now)

        #expect(rows.map(\.contentID) == [old, new])
    }

    @Test func searchFiltersByPasteboard() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let inside = try fixture.record("docker compose up", at: now)
        _ = try fixture.record("docker compose down", at: now)
        try fixture.pasteboards.add(contentID: inside, to: board.id)
        let search = SearchService(database: fixture.database)

        let listed = try search.search("", filter: SearchFilter(pasteboardID: board.id))
        let matched = try search.search("docker", filter: SearchFilter(pasteboardID: board.id))
        let everywhere = try search.search("docker")

        #expect(listed.map(\.contentID) == [inside])
        #expect(matched.map(\.contentID) == [inside])
        #expect(everywhere.count == 2)
    }

    @Test func thePaletteLimitsASearchToANamedPasteboard() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Dev Ops")
        let inside = try fixture.record("docker compose up", at: now)
        _ = try fixture.record("docker compose down", at: now)
        try fixture.pasteboards.add(contentID: inside, to: board.id)
        let palette = PaletteSearch(database: fixture.database)

        #expect(try palette.rows(for: "@dev ops docker", now: now).map(\.contentID) == [inside])
        #expect(try palette.rows(for: "@Dev Ops", now: now).map(\.contentID) == [inside])
        // An unknown name is an ordinary query.
        #expect(try palette.rows(for: "@nothing docker", now: now).isEmpty)
    }

    @Test func aShortcutPutsItsEntryOnTopOfThePalette() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let board = try fixture.pasteboards.create(name: "Work")
        let target = try fixture.record("kubectl get pods -A", at: now.addingTimeInterval(-3_600))
        _ = try fixture.record("pods are small groups of containers", at: now)
        try fixture.pasteboards.add(contentID: target, to: board.id)
        try fixture.pasteboards.setShortcut("pods", contentID: target, in: board.id)

        let rows = try PaletteSearch(database: fixture.database).rows(for: "pods", now: now)

        #expect(rows.first?.contentID == target)
        #expect(rows.first?.text == "kubectl get pods -A")
        #expect(rows.first?.subtitle.hasPrefix("Kürzel pods · Work") == true)
        #expect(rows.filter { $0.contentID == target }.count == 1)
    }
}
