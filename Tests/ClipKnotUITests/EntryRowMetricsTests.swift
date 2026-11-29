import Testing

@testable import ClipKnotUI

@Suite("Entry row metrics")
struct EntryRowMetricsTests {
    @Test func iconColumnAndRowHeightFitAnImageThumbnail() {
        #expect(EntryRowMetrics.iconSide == 32)
        #expect(EntryRowMetrics.rowHeight == EntryRowMetrics.iconSide)
    }

    @MainActor
    @Test func theListRowsUseTheSharedIconColumn() {
        #expect(ClipboardEntryRowView.previewSide == EntryRowMetrics.iconSide)
    }
}
