import Testing

@testable import ClipKnotUI

@Suite struct WrappingLayoutTests {
    @Test func everythingStaysOnOneLineWhenItFits() {
        let lines = WrappingLayout.lines(widths: [50, 50, 50], spacing: 8, maxWidth: 200)
        #expect(lines == [0..<3])
    }

    @Test func aSubviewThatNoLongerFitsStartsTheNextLine() {
        // 50 + 8 + 50 = 108 fits into 120, adding another 8 + 50 does not.
        let lines = WrappingLayout.lines(widths: [50, 50, 50, 50], spacing: 8, maxWidth: 120)
        #expect(lines == [0..<2, 2..<4])
    }

    @Test func theSpacingCountsTowardsTheLineWidth() {
        #expect(WrappingLayout.lines(widths: [60, 60], spacing: 8, maxWidth: 128) == [0..<2])
        #expect(
            WrappingLayout.lines(widths: [60, 60], spacing: 8, maxWidth: 127) == [0..<1, 1..<2])
    }

    @Test func aSubviewWiderThanTheLineStandsAloneAndIsNotDropped() {
        let lines = WrappingLayout.lines(widths: [30, 300, 30], spacing: 8, maxWidth: 100)
        #expect(lines == [0..<1, 1..<2, 2..<3])
    }

    @Test func noSubviewsMakeNoLines() {
        #expect(WrappingLayout.lines(widths: [], spacing: 8, maxWidth: 100).isEmpty)
    }

    @Test func anUnboundedWidthKeepsOneLine() {
        let lines = WrappingLayout.lines(widths: [500, 500, 500], spacing: 8, maxWidth: .infinity)
        #expect(lines == [0..<3])
    }
}
