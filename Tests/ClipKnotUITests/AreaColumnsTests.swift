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
