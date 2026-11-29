import Testing

@testable import ClipKnotUI

@Suite struct DetailInfoLayoutTests {
    @Test func aNarrowPaneStacksTheSections() {
        #expect(DetailInfoLayout.columnCount(forWidth: 300, sectionCount: 3) == 1)
    }

    @Test func aWidePaneSetsAllSectionsSideBySide() {
        #expect(DetailInfoLayout.columnCount(forWidth: 900, sectionCount: 3) == 3)
    }

    @Test func aMediumPaneFitsTwoColumns() {
        #expect(DetailInfoLayout.columnCount(forWidth: 520, sectionCount: 3, spacing: 12) == 2)
    }

    @Test func neverMoreColumnsThanSections() {
        #expect(DetailInfoLayout.columnCount(forWidth: 2_000, sectionCount: 2) == 2)
    }

    @Test func anUnmeasuredOrEmptyPaneGivesOneColumn() {
        #expect(DetailInfoLayout.columnCount(forWidth: 0, sectionCount: 3) == 1)
        #expect(DetailInfoLayout.columnCount(forWidth: 800, sectionCount: 0) == 1)
    }
}
