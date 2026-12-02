import Testing

@testable import ClipKnotUI

@Suite("Entry row metrics")
struct EntryRowMetricsTests {
    @Test func iconColumnFitsAnImageThumbnail() {
        #expect(EntryRowMetrics.iconSide == 32)
        #expect(EntryRowMetrics.rowHeight >= EntryRowMetrics.iconSide)
    }

    @Test func theRowMetricsFollowTheRoomyTableStyle() {
        let style = AreaTableStyle.roomy
        #expect(EntryRowMetrics.iconSide == style.leadingSide)
        #expect(EntryRowMetrics.rowHeight == style.cellMinHeight(hasSubtitle: true))
    }

    @MainActor
    @Test func theListRowsUseTheSharedIconColumn() {
        #expect(ClipboardEntryRowView.previewSide == EntryRowMetrics.iconSide)
    }

    @Test func aOneLineRowIsShorterThanATwoLineRow() {
        #expect(EntryRowMetrics.singleLineRowHeight < EntryRowMetrics.rowHeight)
    }
}

@Suite("Entry row button")
struct EntryRowButtonTests {
    @Test func theHoverFillShowsOnlyWhileThePointerIsOver() {
        #expect(EntryRowButton.hoverFillOpacity(isHovered: false) == 0)
        #expect(EntryRowButton.hoverFillOpacity(isHovered: true) > 0)
    }

    @Test func theHoverFillFitsTheRoundedSquareOfTheButton() {
        #expect(EntryRowButton.hitSide >= 22)
        #expect(EntryRowButton.hitSide <= AreaTableStyle.compact.rowHeight)
    }
}

@Suite("Clipboard row columns")
struct ClipboardRowColumnsTests {
    @Test func theColumnsAfterTheTitleAreAsWideAsTheirPresets() {
        #expect(ClipboardRowColumns.entity == AreaColumnWidth.name.bounds.max)
        #expect(ClipboardRowColumns.size == AreaColumnWidth.size.bounds.ideal)
        #expect(ClipboardRowColumns.status == AreaColumnWidth.status.bounds.ideal)
        #expect(ClipboardRowColumns.copied == AreaColumnWidth.absoluteDate.bounds.ideal)
    }
}
