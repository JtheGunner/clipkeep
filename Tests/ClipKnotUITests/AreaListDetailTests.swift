import Foundation
import SwiftUI
import Testing

@testable import ClipKnotUI

@MainActor
@Suite("Split layout")
struct SplitLayoutTests {
    private let list = SplitLayout.listAboveDetail
    private let parts = SplitLayout.detailParts

    @Test func aSizeInsideTheRangeIsKept() {
        #expect(list.clamped(300) == 300)
    }

    @Test func aTooSmallOrTooLargeSizeIsPulledIntoTheRange() {
        #expect(list.clamped(10) == list.range.lowerBound)
        #expect(list.clamped(5000) == list.range.upperBound)
    }

    @Test func aDamagedSizeFallsBackToTheDefault() {
        #expect(list.clamped(.nan) == list.defaultSize)
        #expect(list.clamped(.infinity) == list.defaultSize)
    }

    @Test func aDragMovesTheStartSizeAndStaysInRange() {
        #expect(list.dragged(start: 260, translation: 40, available: 1000) == 300)
        #expect(list.dragged(start: 260, translation: -500, available: 1000) == 140)
        #expect(list.dragged(start: 260, translation: 900, available: 1000) == 600)
    }

    @Test func theDetailKeepsItsMinimumHeightInAShortWindow() {
        // 500 points leave the detail its 200 minimum, so the list gets at most 300.
        #expect(list.largest(available: 500) == 300)
        #expect(list.dragged(start: 260, translation: 400, available: 500) == 300)
        #expect(list.shown(500, available: 500) == 300)
        // Too short for both minimums: the list keeps its own minimum.
        #expect(list.largest(available: 200) == list.range.lowerBound)
    }

    @Test func theDetailPartsKeepTheirMinimumWidths() {
        #expect(parts.largest(available: 1000) == 1000 - parts.minimumRest)
        #expect(parts.dragged(start: 460, translation: 900, available: 800) == 560)
        #expect(parts.dragged(start: 460, translation: -900, available: 800) == 200)
        #expect(parts.largest(available: 300) == parts.range.lowerBound)
    }

    @Test func everyAreaAndLayoutRemembersItsOwnSize() {
        #expect(list.defaultsKey(area: "snippets") == "areaColumns.snippets.listHeight")
        #expect(list.defaultsKey(area: "snippets") != list.defaultsKey(area: "notes"))
        #expect(list.defaultsKey(area: "clipboard") != parts.defaultsKey(area: "clipboard"))
    }

    @Test func aStoredSizeIsRestoredAndClamped() throws {
        let suite = "SplitLayoutTests.restore"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(list.restoredSize(area: "notes", defaults: defaults) == list.defaultSize)
        defaults.set(340.0, forKey: list.defaultsKey(area: "notes"))
        #expect(list.restoredSize(area: "notes", defaults: defaults) == 340)
        defaults.set(9000.0, forKey: list.defaultsKey(area: "notes"))
        #expect(list.restoredSize(area: "notes", defaults: defaults) == list.range.upperBound)
        // Another area is not affected.
        #expect(list.restoredSize(area: "templates", defaults: defaults) == list.defaultSize)
    }

    @Test func anOldStoredWidthIsNotReadAsAHeight() throws {
        let suite = "SplitLayoutTests.oldWidth"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set(500.0, forKey: "areaColumns.notes.listWidth")
        #expect(list.restoredSize(area: "notes", defaults: defaults) == list.defaultSize)
    }
}

@MainActor
@Suite("Pasteboard list rows")
struct PasteboardCountLabelTests {
    @Test func theLabelNamesTheNumberOfEntries() {
        #expect(PasteboardsModel.countLabel(0) == "Keine Einträge")
        #expect(PasteboardsModel.countLabel(1) == "1 Eintrag")
        #expect(PasteboardsModel.countLabel(7) == "7 Einträge")
    }
}

@MainActor
@Suite("Area list")
struct AreaListTests {
    private struct Item { let id: Int64 }
    private typealias PlainList = AreaList<Item, Int64, EmptyView, EmptyView, EmptyView>

    @Test func theDotFitsTheSharedIconColumn() {
        #expect(PlainList.dotSize <= EntryRowMetrics.iconSide)
    }

    @Test func aRowHasNoSubtitleUnlessGiven() {
        let row = AreaListRowContent(title: "Title")
        #expect(row.subtitle == nil)
        #expect(row.leading == .none)
    }

    @Test func theNotesEmptyStateSaysWhetherLoadingFailed() {
        let empty = AreaEmptyState.notes(loadFailed: false)
        let failed = AreaEmptyState.notes(loadFailed: true)
        #expect(empty.title == "Keine Notizen")
        #expect(failed.title == "Notizen nicht lesbar")
        #expect(empty != failed)
        #expect(empty == AreaEmptyState.notes(loadFailed: false))
    }

    @Test func eachAreaHasItsOwnEmptyState() {
        let states = [
            AreaEmptyState.notes(loadFailed: false), .pasteboards, .templates,
        ]
        #expect(Set(states.map(\.title)).count == 3)
    }

    @Test func leadingKindsCompareByValue() {
        #expect(AreaListLeading.symbol("a") == .symbol("a"))
        #expect(AreaListLeading.symbol("a") != .symbol("b"))
        #expect(AreaListLeading.dot(.red) == .dot(.red))
    }
}
