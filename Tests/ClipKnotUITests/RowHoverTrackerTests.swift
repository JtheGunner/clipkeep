import AppKit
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

    @Test func aRowThatIsNoEntryGetsNoHover() {
        var tracker = RowHoverTracker()
        tracker.hover(row: 1, excluding: [0, 3])
        #expect(tracker.hover(row: 3, excluding: [0, 3]) == [1])
        #expect(tracker.hoveredRow == nil)
    }

    @Test func theFillHasTheShapeOfTheInsetSelection() {
        let row = CGRect(x: 0, y: 44, width: 632, height: 44)
        #expect(RowHoverTracker.fillRect(in: row) == CGRect(x: 10, y: 44, width: 612, height: 44))
    }

    @Test func theSelectionIsClearlyStrongerThanTheHover() {
        let hover = RowHoverTracker.fillOpacity(isHovered: true, isSelected: false)
        #expect(RowHoverTracker.selectionOpacity >= hover * 2)
    }
}

@MainActor
@Suite("Table locator")
struct TableLocatorTests {
    private func makeList(frame: NSRect, in root: NSView) -> NSTableView {
        let scroll = NSScrollView(frame: frame)
        let table = NSTableView(frame: scroll.bounds)
        scroll.documentView = table
        root.addSubview(scroll)
        return table
    }

    @Test func theProbeFindsTheTableItSitsIn() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        let left = makeList(frame: NSRect(x: 0, y: 0, width: 300, height: 300), in: root)
        let right = makeList(frame: NSRect(x: 300, y: 0, width: 300, height: 300), in: root)
        let leftProbe = NSView(frame: NSRect(x: 150, y: 150, width: 0, height: 0))
        let rightProbe = NSView(frame: NSRect(x: 450, y: 150, width: 0, height: 0))
        root.addSubview(leftProbe)
        root.addSubview(rightProbe)
        #expect(TableLocator.table(near: leftProbe, in: root) === left)
        #expect(TableLocator.table(near: rightProbe, in: root) === right)
    }

    @Test func theSmallestSurroundingListWins() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))
        _ = makeList(frame: NSRect(x: 0, y: 0, width: 600, height: 600), in: root)
        let inner = makeList(frame: NSRect(x: 100, y: 100, width: 200, height: 200), in: root)
        let probe = NSView(frame: NSRect(x: 200, y: 200, width: 0, height: 0))
        root.addSubview(probe)
        #expect(TableLocator.table(near: probe, in: root) === inner)
    }

    @Test func aProbeOutsideEveryListFindsNothing() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        _ = makeList(frame: NSRect(x: 0, y: 0, width: 100, height: 100), in: root)
        let probe = NSView(frame: NSRect(x: 400, y: 250, width: 0, height: 0))
        root.addSubview(probe)
        #expect(TableLocator.table(near: probe, in: root) == nil)
    }
}
