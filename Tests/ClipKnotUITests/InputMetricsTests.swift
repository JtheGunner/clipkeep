import SwiftUI
import Testing

@testable import ClipKnotUI

@Suite struct InputMetricsTests {
    @Test func fieldHeightMatchesTheRegularSystemField() {
        #expect(InputMetrics.fieldHeight == 22)
    }

    @Test func textAreaIsRoundedLikeTheSystemTextView() {
        #expect(InputMetrics.textAreaCornerRadius == 6)
        #expect(InputMetrics.textAreaBorderWidth == 1)
        #expect(InputMetrics.textAreaFocusRingWidth == 3)
    }

    @Test func onlyCommandReturnSendsATextArea() {
        #expect(InputTextArea.submits(modifiers: .command))
        #expect(!InputTextArea.submits(modifiers: []))
        #expect(!InputTextArea.submits(modifiers: .shift))
        #expect(!InputTextArea.submits(modifiers: [.command, .shift]))
    }

    @Test func textAreasAreTallerThanSingleLineFields() {
        #expect(InputMetrics.defaultTextAreaMinHeight > InputMetrics.fieldHeight)
    }
}
