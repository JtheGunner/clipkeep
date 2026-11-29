import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct ToolbarSearchFieldTests {
    @Test func symbolIsPlainWithoutSearchTerm() {
        #expect(ToolbarSearchField.symbolName(for: "") == "magnifyingglass")
    }

    @Test func symbolIsFilledWhileSearchTermIsActive() {
        #expect(ToolbarSearchField.symbolName(for: "abc") == "magnifyingglass.circle.fill")
    }
}
