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
    private typealias PlainList = AreaList<Item, Int64, EmptyView>

    @Test func rowMetricsAreSharedByEveryArea() {
        #expect(PlainList.rowSpacing == 8)
        #expect(PlainList.rowPadding == 2)
        #expect(PlainList.dotSize == 12)
        #expect(PlainList.symbolWidth == 20)
    }

    @Test func aRowHasNoSubtitleUnlessGiven() {
        let row = AreaListRowContent(title: "Title")
        #expect(row.subtitle == nil)
        #expect(row.leading == .none)
    }

    @Test func rowsHaveOneMinimumHeight() {
        #expect(PlainList.minimumRowHeight == 34)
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
