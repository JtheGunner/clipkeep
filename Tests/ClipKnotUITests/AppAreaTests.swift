import ClipKnotCore
import Testing

@testable import ClipKnotUI

@Suite struct AppAreaTests {
    @Test func allCasesAreInSidebarOrder() {
        #expect(
            AppArea.allCases == [
                .clipboard, .snippets, .notes, .pasteboards, .templates, .settings,
            ])
        #expect(AppArea.allCases.last == .settings)
    }

    @Test func titlesAreUniqueAndNonEmpty() {
        let titles = AppArea.allCases.map(\.title)
        #expect(titles.allSatisfy { !$0.isEmpty })
        #expect(Set(titles).count == titles.count)
    }

    @Test func symbolNamesAreUniqueAndNonEmpty() {
        let symbols = AppArea.allCases.map(\.symbolName)
        #expect(symbols.allSatisfy { !$0.isEmpty })
        #expect(Set(symbols).count == symbols.count)
    }

    @Test func everyAreaHasItsOwnTileColor() {
        let colors = AppArea.allCases.map(\.tileColor)
        #expect(Set(colors).count == colors.count)
    }

    @Test func rawValueRoundTrips() {
        for area in AppArea.allCases {
            #expect(AppArea(rawValue: area.rawValue) == area)
        }
    }

    @Test func unknownRawValueIsNil() {
        #expect(AppArea(rawValue: "future") == nil)
    }

    @Test func theRemovedImportAreaOpensTheDefault() {
        #expect(AppArea(rawValue: "import") == nil)
    }

    @Test func allAreasAreOfferedWhileAllModulesAreOn() {
        #expect(AppArea.available(modules: Set(AppModule.allCases)) == AppArea.allCases)
    }

    @Test func aSwitchedOffModuleRemovesItsAreaOnly() {
        let areas = AppArea.available(modules: [.snippets, .templates])
        #expect(areas == [.clipboard, .snippets, .templates, .settings])
    }

    @Test func clipboardAndSettingsAreNeverRemoved() {
        let areas = AppArea.available(modules: [])
        #expect(areas == [.clipboard, .settings])
    }

    @Test func defaultIsClipboard() {
        #expect(AppArea.default == .clipboard)
    }

    @Test func theClipboardKeepsItsStoredRawValue() {
        // The last selected area is persisted by raw value; renaming it would reset the choice.
        #expect(AppArea.clipboard.rawValue == "history")
        #expect(AppArea(rawValue: "history") == .clipboard)
    }
}
