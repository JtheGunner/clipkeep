import Testing

@testable import ClipKnotUI

@Suite("Row hover tracker")
struct RowHoverTrackerTests {
    @Test func startsWithNoHoveredRow() {
        #expect(RowHoverTracker().hoveredRow == nil)
    }

    @Test func hoveringARowMarksOnlyThatRow() {
        var tracker = RowHoverTracker()
        #expect(tracker.hover(row: 2) == [2])
        #expect(tracker.hoveredRow == 2)
    }

    @Test func movingToAnotherRowRedrawsTheOldAndTheNewRow() {
        var tracker = RowHoverTracker()
        tracker.hover(row: 2)
        #expect(tracker.hover(row: 4) == [2, 4])
        #expect(tracker.hoveredRow == 4)
    }

    @Test func hoveringTheSameRowAgainChangesNothing() {
        var tracker = RowHoverTracker()
        tracker.hover(row: 1)
        #expect(tracker.hover(row: 1).isEmpty)
    }

    @Test func aNegativeRowMeansThePointerIsOverNoRow() {
        var tracker = RowHoverTracker()
        tracker.hover(row: 3)
        #expect(tracker.hover(row: -1) == [3])
        #expect(tracker.hoveredRow == nil)
    }

    @Test func leavingTheListClearsTheHover() {
        var tracker = RowHoverTracker()
        tracker.hover(row: 0)
        #expect(tracker.clear() == [0])
        #expect(tracker.hoveredRow == nil)
        #expect(tracker.clear().isEmpty)
    }

    @Test func onlyAnUnselectedHoveredRowIsFilled() {
        #expect(RowHoverTracker.fillOpacity(isHovered: true, isSelected: false) > 0)
        #expect(RowHoverTracker.fillOpacity(isHovered: true, isSelected: true) == 0)
        #expect(RowHoverTracker.fillOpacity(isHovered: false, isSelected: false) == 0)
    }
}
