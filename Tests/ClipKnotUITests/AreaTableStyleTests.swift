import Testing

@testable import ClipKnotUI

@Suite("Area table style")
struct AreaTableStyleTests {
    @Test func roomyIsTallerThanCompact() {
        #expect(AreaTableStyle.roomy.rowHeight > AreaTableStyle.compact.rowHeight)
    }

    @Test func aSubtitleMakesARowTaller() {
        for style in [AreaTableStyle.compact, .roomy] {
            #expect(style.rowHeight(hasSubtitle: true) > style.rowHeight(hasSubtitle: false))
        }
    }

    @Test func roomyValuesMatchTheDesign() {
        let style = AreaTableStyle.roomy
        #expect(style.rowHeight == 38)
        #expect(style.rowHeightWithSubtitle == 52)
        #expect(style.cellSpacing == 12)
        #expect(style.leadingSide == 32)
        #expect(style.alternatesRowBackgrounds == false)
    }

    @Test func compactRowIs28() {
        #expect(AreaTableStyle.compact.rowHeight == 28)
    }
}
