import Testing

@testable import ClipKnotUI

@Suite struct InputMetricsTests {
    @Test func fieldHeightMatchesTheRegularSystemField() {
        #expect(InputMetrics.fieldHeight == 22)
    }

    @Test func textAreasAreTallerThanSingleLineFields() {
        #expect(InputMetrics.defaultTextAreaMinHeight > InputMetrics.fieldHeight)
    }
}
