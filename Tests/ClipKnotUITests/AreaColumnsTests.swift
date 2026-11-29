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
