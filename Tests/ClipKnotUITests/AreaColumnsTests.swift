import Foundation
import SwiftUI
import Testing

@testable import ClipKnotUI

@MainActor
@Suite("Area columns")
struct AreaColumnsTests {
    private typealias Columns = AreaColumns<EmptyView, EmptyView, EmptyView>

    @Test func aWidthInsideTheRangeIsKept() {
        #expect(Columns.clamped(300) == 300)
    }

    @Test func aTooNarrowOrTooWideWidthIsPulledIntoTheRange() {
        #expect(Columns.clamped(10) == Columns.widthRange.lowerBound)
        #expect(Columns.clamped(5000) == Columns.widthRange.upperBound)
    }

    @Test func aDragMovesTheStartWidthAndStaysInRange() {
        #expect(Columns.draggedWidth(start: 260, translation: 40, available: 1000) == 300)
        #expect(Columns.draggedWidth(start: 260, translation: -500, available: 1000) == 200)
        #expect(Columns.draggedWidth(start: 260, translation: 900, available: 1000) == 520)
    }

    @Test func theDetailKeepsItsMinimumWidthInANarrowWindow() {
        #expect(Columns.draggedWidth(start: 260, translation: 400, available: 700) == 380)
        // Too narrow for both minimums: the list keeps its own minimum.
        #expect(Columns.widestList(available: 400) == Columns.widthRange.lowerBound)
    }

    @Test func everyAreaRemembersItsOwnWidth() {
        #expect(Columns.defaultsKey(area: "snippets") == "areaColumns.snippets.listWidth")
        #expect(Columns.defaultsKey(area: "snippets") != Columns.defaultsKey(area: "notes"))
    }

    @Test func aNarrowWindowNeverOverflows() {
        #expect(Columns.minimumTotalWidth == 520)
        // Below the sum of both minimums the list keeps 200 and the detail gets the rest.
        #expect(Columns.detailWidth(available: 480, listWidth: 400) == 280)
        #expect(Columns.detailWidth(available: 150, listWidth: 400) == 0)
        // Wide enough: the detail keeps at least its minimum.
        #expect(Columns.detailWidth(available: 700, listWidth: 520) >= Columns.minimumDetailWidth)
    }

    @Test func aStoredWidthIsRestored() throws {
        let suite = "AreaColumnsTests.restore"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(Columns.restoredWidth(area: "snippets", defaults: defaults) == Columns.defaultWidth)
        defaults.set(340.0, forKey: Columns.defaultsKey(area: "snippets"))
        #expect(Columns.restoredWidth(area: "snippets", defaults: defaults) == 340)
        defaults.set(9000.0, forKey: Columns.defaultsKey(area: "snippets"))
        #expect(
            Columns.restoredWidth(area: "snippets", defaults: defaults)
                == Columns.widthRange.upperBound)
    }

    @Test func aHeightIsClampedAndTheDetailKeepsItsMinimumHeight() {
        let range = AreaSplitAxis.vertical.range
        #expect(Columns.clamped(10, axis: .vertical) == range.lowerBound)
        #expect(Columns.clamped(5000, axis: .vertical) == range.upperBound)
        #expect(Columns.clamped(.nan, axis: .vertical) == AreaSplitAxis.vertical.defaultSize)
        // 500 points leave the detail its 200 minimum, so the table gets at most 300.
        #expect(Columns.widestList(available: 500, axis: .vertical) == 300)
        #expect(
            Columns.draggedWidth(start: 260, translation: 400, available: 500, axis: .vertical)
                == 300)
        #expect(
            Columns.draggedWidth(start: 260, translation: -400, available: 500, axis: .vertical)
                == range.lowerBound)
        // Too short for both minimums: the table keeps its own minimum.
        #expect(Columns.widestList(available: 200, axis: .vertical) == range.lowerBound)
    }

    @Test func aStoredHeightIsKeptApartFromTheWidth() throws {
        let suite = "AreaColumnsTests.restoreHeight"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(
            Columns.defaultsKey(area: "snippets", axis: .vertical)
                == "areaColumns.snippets.listHeight")
        #expect(
            Columns.defaultsKey(area: "snippets", axis: .vertical)
                != Columns.defaultsKey(area: "snippets"))

        // An old stored width is not read as a height.
        defaults.set(500.0, forKey: Columns.defaultsKey(area: "snippets"))
        #expect(
            Columns.restoredWidth(area: "snippets", axis: .vertical, defaults: defaults)
                == AreaSplitAxis.vertical.defaultSize)
        defaults.set(340.0, forKey: Columns.defaultsKey(area: "snippets", axis: .vertical))
        #expect(Columns.restoredWidth(area: "snippets", axis: .vertical, defaults: defaults) == 340)
        defaults.set(9000.0, forKey: Columns.defaultsKey(area: "snippets", axis: .vertical))
        #expect(
            Columns.restoredWidth(area: "snippets", axis: .vertical, defaults: defaults)
                == AreaSplitAxis.vertical.range.upperBound)
    }

    @Test func aDamagedWidthFallsBackToTheDefault() {
        #expect(Columns.clamped(.nan) == Columns.defaultWidth)
        #expect(Columns.clamped(.infinity) == Columns.defaultWidth)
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
