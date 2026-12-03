import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ClipboardRowColumnsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func row(text: String, kind: String) -> ClipboardRow {
        ClipboardRow(
            hit: SearchHit(
                contentID: 7, text: text, kind: kind, lastCopiedAt: now, occurrenceCount: 1,
                lastAppName: nil, lastWindowTitle: nil, lastURL: nil))
    }

    // MARK: - Size

    @Test func aTextRowSizeIsItsCharacterCount() {
        #expect(row(text: "hello", kind: "text").sizeLabel == "5 Zeichen")
        #expect(row(text: "x", kind: "text").sizeLabel == "1 Zeichen")
        #expect(
            row(text: String(repeating: "a", count: 12_345), kind: "text").sizeLabel
                == "12345 Zeichen")
    }

    @Test func aColourRowSizeIsItsHexValue() {
        #expect(row(text: "#f80", kind: "color").sizeLabel == "#FF8800")
    }

    @Test func anImageRowHasNoSizeUntilItsThumbnailIsMade() {
        #expect(row(text: "", kind: "image").sizeLabel == nil)
    }

    // MARK: - Text

    @Test func aRowKeepsTheStoredTextWithItsLineBreaks() {
        let text = "first\n    second"
        let base = row(text: text, kind: "text")
        #expect(base.text == text)
        #expect(base.with(isPinned: true, isStarred: true).with(entity: nil).text == text)
    }

    // MARK: - Entity

    @Test func aRowHasNoEntityUntilOneIsSet() {
        #expect(row(text: "hello", kind: "text").entity == nil)
    }

    @Test func theMostSpecificEntityIsShownWithTheCountOfTheOthers() {
        let entities = [
            EntityFilter(kind: "domain", value: "github.com"),
            EntityFilter(kind: "repo", value: "github.com/groue/grdb.swift"),
        ]
        let label = RowEntity(entities: entities)
        #expect(label?.value == "github.com/groue/grdb.swift")
        #expect(label?.kindName == "Repo")
        #expect(label?.othersCount == 1)
    }

    @Test func aTicketComesBeforeARepoAndADomain() {
        let label = RowEntity(entities: [
            EntityFilter(kind: "domain", value: "example.com"),
            EntityFilter(kind: "ticket", value: "CLIPK-1"),
            EntityFilter(kind: "repo", value: "a/b"),
        ])
        #expect(label?.value == "CLIPK-1")
        #expect(label?.othersCount == 2)
    }

    @Test func noEntitiesMeansNoLabel() {
        #expect(RowEntity(entities: []) == nil)
    }

    @Test func settingTheEntityKeepsTheRestOfTheRow() {
        let base = row(text: "hello", kind: "text").with(isPinned: true, isStarred: false)
        let entity = RowEntity(entities: [EntityFilter(kind: "repo", value: "a/b")])
        let updated = base.with(entity: entity)
        #expect(updated.entity == entity)
        #expect(updated.isPinned)
        #expect(updated.contentID == base.contentID)
        #expect(updated.with(isPinned: false, isStarred: true).entity == entity)
    }

    @Test func theBrowserLoadsTheEntitiesOfSeveralContentsAtOnce() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let database = try temp.open()
        let store = ContentStore(database: database)
        let browser = ClipboardBrowser(database: database)
        let repo = try store.record(text: "https://github.com/groue/GRDB.swift")
        let plain = try store.record(text: "just words")

        let byContent = try browser.entities(contentIDs: [repo.contentID, plain.contentID])

        #expect(byContent[repo.contentID]?.value == "github.com/groue/grdb.swift")
        #expect(byContent[repo.contentID]?.othersCount == 1)
        #expect(byContent[plain.contentID] == nil)
        #expect(try browser.entities(contentIDs: []).isEmpty)
    }
}
