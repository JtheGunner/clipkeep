import ClipKnotCore
import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct PasteboardsModelTests {
    @MainActor private struct Fixture {
        let contents: ContentStore
        let store: PasteboardStore
        let model: PasteboardsModel

        init() throws {
            let path = FileManager.default.temporaryDirectory
                .appendingPathComponent("PasteboardsModelTests-\(UUID().uuidString).db").path
            let database = try Database(path: path, key: Data(repeating: 7, count: 32))
            try Schema.migrator.migrate(database)
            contents = ContentStore(database: database)
            store = PasteboardStore(database: database)
            model = PasteboardsModel(store: store)
        }

        /// A pasteboard holding one entry with the given text.
        func board(_ name: String, entry text: String? = nil) throws -> (Int64, Int64?) {
            let board = try store.create(name: name)
            guard let text else { return (board.id, nil) }
            let contentID = try contents.record(text: text).contentID
            try store.add(contentID: contentID, to: board.id)
            return (board.id, contentID)
        }
    }

    @Test func startsEmpty() throws {
        let fixture = try Fixture()
        fixture.model.reload()
        #expect(fixture.model.boards.isEmpty)
        #expect(fixture.model.selectedID == nil)
        #expect(fixture.model.entries.isEmpty)
        #expect(fixture.model.problem == nil)
    }

    @Test func reloadSelectsTheFirstPasteboardAndListsItsEntries() throws {
        let fixture = try Fixture()
        let (first, _) = try fixture.board("Alpha", entry: "eins")
        _ = try fixture.board("Beta")
        fixture.model.reload()
        #expect(fixture.model.boards.map(\.name) == ["Alpha", "Beta"])
        #expect(fixture.model.selectedID == first)
        #expect(fixture.model.entries.map(\.text) == ["eins"])
    }

    @Test func selectingAnotherPasteboardShowsItsEntries() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha", entry: "eins")
        let (second, _) = try fixture.board("Beta", entry: "zwei")
        fixture.model.reload()
        fixture.model.select(second)
        #expect(fixture.model.entries.map(\.text) == ["zwei"])
    }

    @Test func creatingSelectsTheNewPasteboard() throws {
        let fixture = try Fixture()
        fixture.model.reload()
        #expect(fixture.model.create(name: "Neu"))
        #expect(fixture.model.boards.map(\.name) == ["Neu"])
        #expect(fixture.model.selectedID == fixture.model.boards.first?.id)
    }

    @Test func creatingWithAnEmptyOrTakenNameIsRefusedWithAMessage() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha")
        fixture.model.reload()
        #expect(!fixture.model.create(name: "  "))
        #expect(fixture.model.problem == "Der Name darf nicht leer sein.")
        #expect(!fixture.model.create(name: "alpha"))
        #expect(fixture.model.problem == "Ein Pasteboard „alpha“ gibt es schon.")
        #expect(fixture.model.boards.count == 1)
    }

    @Test func renamingChangesTheSelectedPasteboard() throws {
        let fixture = try Fixture()
        let (id, _) = try fixture.board("Alpha")
        fixture.model.reload()
        #expect(fixture.model.rename(id: id, to: "Omega"))
        #expect(fixture.model.boards.map(\.name) == ["Omega"])
        #expect(fixture.model.selectedID == id)
    }

    @Test func deletingKeepsTheEntriesInTheClipboard() throws {
        let fixture = try Fixture()
        let (_, contentID) = try fixture.board("Alpha", entry: "eins")
        fixture.model.reload()
        fixture.model.delete(id: try #require(fixture.model.selectedID))
        #expect(fixture.model.boards.isEmpty)
        #expect(fixture.model.selectedID == nil)
        #expect(fixture.model.entries.isEmpty)
        let stillThere = try fixture.contents.record(text: "eins").contentID
        #expect(stillThere == contentID)
    }

    @Test func deletingSelectsTheRemainingPasteboard() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha")
        let (second, _) = try fixture.board("Beta")
        fixture.model.reload()
        fixture.model.delete(id: try #require(fixture.model.selectedID))
        #expect(fixture.model.selectedID == second)
    }

    @Test func renamingAnotherRowKeepsTheSelection() throws {
        let fixture = try Fixture()
        let (first, _) = try fixture.board("Alpha")
        let (second, _) = try fixture.board("Beta")
        fixture.model.reload()
        #expect(fixture.model.selectedID == first)
        #expect(fixture.model.rename(id: second, to: "Gamma"))
        #expect(fixture.model.boards.map(\.name) == ["Alpha", "Gamma"])
        #expect(fixture.model.selectedID == first)
    }

    @Test func renamingToATakenNameIsRefusedWithAMessage() throws {
        let fixture = try Fixture()
        let (first, _) = try fixture.board("Alpha")
        _ = try fixture.board("Beta")
        fixture.model.reload()
        #expect(!fixture.model.rename(id: first, to: "Beta"))
        #expect(fixture.model.problem == "Ein Pasteboard „Beta“ gibt es schon.")
    }

    @Test func deletingAnotherRowKeepsTheSelectionAndItsEntries() throws {
        let fixture = try Fixture()
        let (first, _) = try fixture.board("Alpha", entry: "eins")
        let (second, _) = try fixture.board("Beta")
        fixture.model.reload()
        fixture.model.delete(id: second)
        #expect(fixture.model.boards.map(\.id) == [first])
        #expect(fixture.model.selectedID == first)
        #expect(fixture.model.entries.map(\.text) == ["eins"])
    }

    @Test func aShortcutCanBeSetAndCleared() throws {
        let fixture = try Fixture()
        let (_, contentID) = try fixture.board("Alpha", entry: "eins")
        fixture.model.reload()
        let id = try #require(contentID)
        #expect(fixture.model.setShortcut("mail", for: id))
        #expect(fixture.model.entries.first?.shortcut == "mail")
        fixture.model.clearShortcut(for: id)
        #expect(fixture.model.entries.first?.shortcut == nil)
    }

    @Test func aTakenOrInvalidShortcutIsRefusedWithAMessage() throws {
        let fixture = try Fixture()
        let (_, first) = try fixture.board("Alpha", entry: "eins")
        let (_, second) = try fixture.board("Beta", entry: "zwei")
        fixture.model.reload()
        #expect(fixture.model.setShortcut("mail", for: try #require(first)))
        fixture.model.select(try fixture.store.list().last?.id)
        #expect(!fixture.model.setShortcut("mail", for: try #require(second)))
        #expect(
            fixture.model.problem
                == "Das Kürzel „mail“ gehört schon zu einem Eintrag im Pasteboard „Alpha“.")
        #expect(!fixture.model.setShortcut("zwei wörter", for: try #require(second)))
        #expect(fixture.model.problem?.hasPrefix("Ein Kürzel besteht aus einem Wort") == true)
    }

    @Test func removingAnEntryLeavesThePasteboard() throws {
        let fixture = try Fixture()
        let (_, contentID) = try fixture.board("Alpha", entry: "eins")
        fixture.model.reload()
        fixture.model.removeEntry(try #require(contentID))
        #expect(fixture.model.entries.isEmpty)
        #expect(fixture.model.boards.first?.entryCount == 0)
    }

    @Test func removingAnEntryKeepsItInTheClipboardHistory() throws {
        let fixture = try Fixture()
        let (_, contentID) = try fixture.board("Alpha", entry: "eins")
        fixture.model.reload()
        let id = try #require(contentID)
        fixture.model.removeEntry(id)
        #expect(try fixture.contents.occurrenceCount(contentID: id) == 1)
    }

    @Test func removingTheSelectedEntryTakesItOutAndClearsTheSelection() throws {
        let fixture = try Fixture()
        let (_, contentID) = try fixture.board("Alpha", entry: "eins")
        fixture.model.reload()
        fixture.model.selectedEntryID = contentID
        fixture.model.removeSelectedEntry()
        #expect(fixture.model.entries.isEmpty)
        #expect(fixture.model.selectedEntryID == nil)
        #expect(fixture.model.problem == nil)
    }

    @Test func removingTheSelectedEntryWithoutASelectionChangesNothing() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha", entry: "eins")
        fixture.model.reload()
        fixture.model.removeSelectedEntry()
        #expect(fixture.model.entries.map(\.text) == ["eins"])
        #expect(fixture.model.problem == nil)
    }

    @Test func removingAnotherEntryKeepsTheSelection() throws {
        let fixture = try Fixture()
        let (board, first) = try fixture.board("Alpha", entry: "eins")
        let second = try fixture.contents.record(text: "zwei").contentID
        try fixture.store.add(contentID: second, to: board)
        fixture.model.reload()
        fixture.model.selectedEntryID = second
        fixture.model.removeEntry(try #require(first))
        #expect(fixture.model.selectedEntryID == second)
    }

    @Test func switchingThePasteboardDropsAnEntrySelectionItDoesNotHold() throws {
        let fixture = try Fixture()
        let (_, first) = try fixture.board("Alpha", entry: "eins")
        let (other, _) = try fixture.board("Beta", entry: "zwei")
        fixture.model.reload()
        fixture.model.selectedEntryID = first
        fixture.model.select(other)
        #expect(fixture.model.selectedEntryID == nil)
        fixture.model.removeSelectedEntry()
        #expect(fixture.model.entries.map(\.text) == ["zwei"])
    }

    @Test func theRemovalLabelSaysThatTheEntryStaysInTheClipboard() {
        #expect(
            PasteboardsModel.removeEntryTitle
                == "Aus Pasteboard entfernen (bleibt in der Zwischenablage)")
    }

    @Test func entryTitlesUseTheFirstLineAndAreShortened() {
        #expect(PasteboardsModel.title(of: "  erste\nzweite") == "erste")
        #expect(PasteboardsModel.title(of: String(repeating: "x", count: 100)).count == 48)
        #expect(PasteboardsModel.title(of: String(repeating: "x", count: 100)).hasSuffix("…"))
        #expect(PasteboardsModel.title(of: "\n\n") == "")
    }

    @Test func reloadDropsASelectionThatNoLongerExists() throws {
        let fixture = try Fixture()
        let (id, _) = try fixture.board("Alpha")
        fixture.model.reload()
        try fixture.store.delete(id: id)
        fixture.model.reload()
        #expect(fixture.model.selectedID == nil)
    }
}

// MARK: - Search

extension PasteboardsModelTests {
    @Test func searchFiltersByNameCaseInsensitively() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha Projekt")
        _ = try fixture.board("Beta")
        fixture.model.reload()
        fixture.model.searchText = "ALPHA proj"
        #expect(fixture.model.visibleBoards.map(\.name) == ["Alpha Projekt"])
        fixture.model.searchText = "  "
        #expect(fixture.model.visibleBoards.count == 2)
        fixture.model.searchText = "gamma"
        #expect(fixture.model.visibleBoards.isEmpty)
        #expect(fixture.model.boards.count == 2)
    }

    @Test func searchDoesNotLookIntoEntries() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha", entry: "geheim")
        fixture.model.reload()
        fixture.model.searchText = "geheim"
        #expect(fixture.model.visibleBoards.isEmpty)
    }

    @Test func aHiddenSelectionStaysWithItsEntriesAndIgnoresAClearedBinding() throws {
        let fixture = try Fixture()
        let (alpha, _) = try fixture.board("Alpha", entry: "eins")
        _ = try fixture.board("Beta")
        fixture.model.reload()
        fixture.model.searchText = "beta"
        fixture.model.selectFromList(nil)
        #expect(fixture.model.selectedID == alpha)
        #expect(fixture.model.entries.map(\.text) == ["eins"])
        fixture.model.searchText = ""
        #expect(fixture.model.selectedVisibleBoard?.id == alpha)
    }

    @Test func selectingAnotherVisibleRowWorksWhileFiltering() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha")
        let (beta, _) = try fixture.board("Beta")
        fixture.model.reload()
        fixture.model.searchText = "beta"
        fixture.model.selectFromList(beta)
        #expect(fixture.model.selectedID == beta)
    }

    @Test func creatingClearsTheSearchAndSelectsTheNewBoard() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha")
        fixture.model.reload()
        fixture.model.searchText = "alpha"
        #expect(fixture.model.create(name: "Neu"))
        #expect(fixture.model.searchText.isEmpty)
        #expect(fixture.model.selectedVisibleBoard?.name == "Neu")
    }

    @Test func aRefusedCreationKeepsTheSearch() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha")
        fixture.model.reload()
        fixture.model.searchText = "alpha"
        #expect(!fixture.model.create(name: "Alpha"))
        #expect(fixture.model.searchText == "alpha")
    }

    @Test func reloadKeepsTheSearchAndSelectsTheFirstVisibleBoard() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha")
        let (beta, _) = try fixture.board("Beta")
        fixture.model.searchText = "beta"
        fixture.model.reload()
        #expect(fixture.model.searchText == "beta")
        #expect(fixture.model.selectedID == beta)
    }

    @Test func reloadKeepsAHiddenSelection() throws {
        let fixture = try Fixture()
        let (alpha, _) = try fixture.board("Alpha")
        _ = try fixture.board("Beta")
        fixture.model.reload()
        fixture.model.searchText = "beta"
        fixture.model.reload()
        #expect(fixture.model.selectedID == alpha)
    }

    @Test func aHiddenBoardIsNotOfferedForDeletion() throws {
        let fixture = try Fixture()
        let (alpha, _) = try fixture.board("Alpha")
        _ = try fixture.board("Beta")
        fixture.model.reload()
        #expect(fixture.model.selectedVisibleBoard?.id == alpha)
        fixture.model.searchText = "beta"
        #expect(fixture.model.selectedVisibleBoard == nil)
    }

    // MARK: - Sorting

    @Test func boardsAreSortedByNameAscendingByDefault() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Beta")
        _ = try fixture.board("alpha")
        fixture.model.reload()
        #expect(fixture.model.visibleBoards.map(\.name) == ["alpha", "Beta"])
    }

    @Test func boardsCanBeSortedByTheirEntryCount() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Leer")
        _ = try fixture.board("Eins", entry: "a")
        let (_, _) = try fixture.board("Auch eins", entry: "b")
        fixture.model.reload()
        fixture.model.setSort(.entries, ascending: false)
        #expect(fixture.model.visibleBoards.first?.entryCount == 1)
        #expect(fixture.model.visibleBoards.last?.name == "Leer")
        fixture.model.setSort(.entries, ascending: true)
        #expect(fixture.model.visibleBoards.first?.name == "Leer")
    }

    @Test func equalEntryCountsFallBackToTheName() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Zebra", entry: "a")
        _ = try fixture.board("Apfel", entry: "b")
        fixture.model.reload()
        fixture.model.setSort(.entries, ascending: false)
        #expect(fixture.model.visibleBoards.map(\.name) == ["Apfel", "Zebra"])
    }

    @Test func boardsCanBeSortedByCreationDate() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Erst")
        _ = try fixture.board("Zweit")
        fixture.model.reload()
        fixture.model.setSort(.created, ascending: false)
        #expect(fixture.model.visibleBoards.map(\.name) == ["Zweit", "Erst"])
    }

    @Test func sortingKeepsTheSelection() throws {
        let fixture = try Fixture()
        let (alpha, _) = try fixture.board("Alpha")
        _ = try fixture.board("Beta")
        fixture.model.reload()
        fixture.model.setSort(.name, ascending: false)
        #expect(fixture.model.selectedID == alpha)
    }

    // MARK: - Entries

    @Test func entriesCarryTheEntityOfTheirContent() throws {
        let fixture = try Fixture()
        let (_, contentID) = try fixture.board("Alpha", entry: "siehe CLIPK-12 im Repo")
        fixture.model.entityLoader = { ids in
            ids.contains(contentID ?? -1)
                ? [
                    contentID ?? -1: RowEntity(entities: [
                        EntityFilter(kind: "ticket", value: "CLIPK-12")
                    ])!
                ]
                : [:]
        }
        fixture.model.reload()
        #expect(fixture.model.entities[contentID ?? -1]?.value == "CLIPK-12")
    }

    @Test func theLineUnderAnEntryTitleHasItsSize() throws {
        let fixture = try Fixture()
        _ = try fixture.board("Alpha", entry: "eins")
        fixture.model.reload()
        let entry = try #require(fixture.model.entries.first)
        #expect(PasteboardsModel.detailLine(of: entry, imageSize: nil) == "4 Zeichen")
    }

    @Test func aThumbnailSizeIsKeptForTheLineUnderTheTitle() throws {
        let fixture = try Fixture()
        fixture.model.setPixelSize(PixelSize(width: 40, height: 20), for: 9)
        #expect(fixture.model.imagePixelSizes[9] == PixelSize(width: 40, height: 20))
        fixture.model.setPixelSize(nil, for: 9)
        #expect(fixture.model.imagePixelSizes[9] == nil)
    }

    @Test func entriesAreIdentifiedByTheirContent() throws {
        let fixture = try Fixture()
        let (_, contentID) = try fixture.board("Alpha", entry: "eins")
        fixture.model.reload()
        #expect(fixture.model.entries.first?.id == contentID)
    }
}
