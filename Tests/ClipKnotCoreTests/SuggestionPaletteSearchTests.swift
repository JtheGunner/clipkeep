import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct SuggestionPaletteSearchTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let mail = "com.example.mail"

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let actions: ItemActions
        let control = PasteControl()

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            actions = ItemActions(database: database)
        }

        var suggestions: PasteSuggestions {
            PasteSuggestions(database: database, control: control)
        }

        func palette(into bundleID: String?) -> SuggestionPaletteSearch {
            SuggestionPaletteSearch(
                search: PaletteSearch(database: database), suggestions: suggestions
            ).targeting(bundleID)
        }
    }

    /// Records an entry copied `daysAgo` days before `now`.
    private func copy(
        _ text: String, daysAgo: Double, in fixture: Fixture, kind: ContentKind? = nil
    ) throws -> Int64 {
        let date = now.addingTimeInterval(-daysAgo * 86_400)
        guard let kind else {
            return try fixture.store.record(text: text, copiedAt: date).contentID
        }
        return try fixture.store.record(text: text, copiedAt: date, kind: kind).contentID
    }

    private func pin(_ id: Int64, in fixture: Fixture) throws {
        try fixture.actions.setPinned(true, contentID: id, now: now)
    }

    private func star(_ id: Int64, in fixture: Fixture) throws {
        try fixture.actions.setStarred(true, contentID: id, now: now)
    }

    private func pasteIntoMail(_ id: Int64, in fixture: Fixture) throws {
        try fixture.suggestions.recordPaste(
            contentID: id, targetBundleID: mail, at: now.addingTimeInterval(-86_400))
    }

    @Test func showsSuggestionsThenPinnedThenFavourites() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let suggested = try copy("suggested entry", daysAgo: 9, in: fixture)
        let favourite = try copy("favourite entry", daysAgo: 2, in: fixture)
        let pinned = try copy("pinned entry", daysAgo: 5, in: fixture)
        _ = try copy("ordinary entry", daysAgo: 1, in: fixture)
        try pasteIntoMail(suggested, in: fixture)
        try star(favourite, in: fixture)
        try pin(pinned, in: fixture)

        let rows = try fixture.palette(into: mail).rows(for: "", now: now)

        #expect(rows.map(\.contentID) == [suggested, pinned, favourite])
        #expect(rows.map(\.isSuggested) == [true, false, false])
        #expect(rows.first?.subtitle.hasPrefix("Vorschlag: Ziel-App · ") == true)
    }

    @Test func listsNoEntryTwice() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let all = try copy("suggested, pinned and starred", daysAgo: 3, in: fixture)
        let both = try copy("pinned and starred", daysAgo: 2, in: fixture)
        try pasteIntoMail(all, in: fixture)
        for id in [all, both] {
            try pin(id, in: fixture)
            try star(id, in: fixture)
        }

        let rows = try fixture.palette(into: mail).rows(for: "  ", now: now)

        #expect(rows.map(\.contentID) == [all, both])
        #expect(rows.first?.isSuggested == true)
    }

    @Test func pinnedAndFavouritesAreEachNewestFirst() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let oldPinned = try copy("old pinned", daysAgo: 8, in: fixture)
        let newPinned = try copy("new pinned", daysAgo: 6, in: fixture)
        let oldFavourite = try copy("old favourite", daysAgo: 4, in: fixture)
        let newFavourite = try copy("new favourite", daysAgo: 2, in: fixture)
        try pin(oldPinned, in: fixture)
        try pin(newPinned, in: fixture)
        try star(oldFavourite, in: fixture)
        try star(newFavourite, in: fixture)

        let rows = try fixture.palette(into: nil).rows(for: "", now: now)

        #expect(rows.map(\.contentID) == [newPinned, oldPinned, newFavourite, oldFavourite])
    }

    @Test func manyPinnedEntriesDoNotCrowdOutTheFavourites() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let favourite = try copy("favourite entry", daysAgo: 30, in: fixture)
        try star(favourite, in: fixture)
        for index in 0..<(PaletteSearch.rowLimit + 2) {
            let id = try copy("pinned number \(index)", daysAgo: Double(index + 1), in: fixture)
            try pin(id, in: fixture)
            try star(id, in: fixture)
        }

        let rows = try fixture.palette(into: nil).rows(for: "", now: now)

        #expect(rows.count == PaletteSearch.rowLimit + 1)
        #expect(rows.last?.contentID == favourite)
    }

    @Test func leavesOutSecretsAndDeletedEntries() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let secret = try copy("parked placeholder", daysAgo: 2, in: fixture, kind: .secret)
        let deleted = try copy("deleted entry", daysAgo: 3, in: fixture)
        try pin(secret, in: fixture)
        try star(deleted, in: fixture)
        _ = try fixture.actions.delete(contentID: deleted, now: now)

        #expect(try fixture.palette(into: nil).rows(for: "", now: now).isEmpty)
    }

    @Test func withSuggestionsOffOnlyPinnedAndFavouritesRemain() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let suggested = try copy("suggested entry", daysAgo: 9, in: fixture)
        let pinned = try copy("pinned entry", daysAgo: 5, in: fixture)
        let favourite = try copy("favourite entry", daysAgo: 2, in: fixture)
        try pasteIntoMail(suggested, in: fixture)
        try pin(pinned, in: fixture)
        try star(favourite, in: fixture)
        try fixture.control.setSuggestsNextPaste(false)

        let rows = try fixture.palette(into: mail).rows(for: "", now: now)

        #expect(rows.map(\.contentID) == [pinned, favourite])
        #expect(rows.allSatisfy { !$0.isSuggested })
    }

    @Test func aQuerySearchesTheWholeHistoryAsTheHistoryDoes() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let pinned = try copy("deploy notes pinned", daysAgo: 5, in: fixture)
        _ = try copy("deploy notes ordinary", daysAgo: 1, in: fixture)
        try pin(pinned, in: fixture)

        let rows = try fixture.palette(into: mail).rows(for: "deploy", now: now)

        #expect(
            rows == (try PaletteSearch(database: fixture.database).rows(for: "deploy", now: now)))
        #expect(rows.count == 2)
    }

    @Test func theHistoryListsByLatestCopyOnly() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let pinned = try copy("pinned entry", daysAgo: 5, in: fixture)
        let favourite = try copy("favourite entry", daysAgo: 3, in: fixture)
        let ordinary = try copy("ordinary entry", daysAgo: 1, in: fixture)
        try pasteIntoMail(pinned, in: fixture)
        try pin(pinned, in: fixture)
        try star(favourite, in: fixture)

        let rows = try PaletteSearch(database: fixture.database).rows(for: "", now: now)

        #expect(rows.map(\.contentID) == [ordinary, favourite, pinned])
        #expect(rows.allSatisfy { !$0.isSuggested })
    }
}
