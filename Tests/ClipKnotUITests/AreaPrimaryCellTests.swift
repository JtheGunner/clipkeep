import ClipKnotCore
import Testing

@testable import ClipKnotUI

@Suite("Area primary cell")
@MainActor
struct AreaPrimaryCellTests {
    @Test func noSubtitleMeansNoSecondLine() {
        #expect(AreaPrimaryCell.hasSubtitle(nil) == false)
        #expect(AreaPrimaryCell.hasSubtitle("") == false)
        #expect(AreaPrimaryCell.hasSubtitle("   ") == false)
    }

    @Test func aTextMeansASecondLine() {
        #expect(AreaPrimaryCell.hasSubtitle("git"))
    }

    @Test func tilesWithDifferentTextDiffer() {
        #expect(AreaListLeading.tile("SQL") != AreaListLeading.tile("YML"))
        #expect(AreaListLeading.tile("SQL") == AreaListLeading.tile("SQL"))
    }

    @Test func snippetLanguagesHaveShortTileCodes() {
        #expect(SnippetLanguage.shell.shortCode == "SH")
        #expect(SnippetLanguage.sql.shortCode == "SQL")
        #expect(SnippetLanguage.yaml.shortCode == "YML")
    }
}
