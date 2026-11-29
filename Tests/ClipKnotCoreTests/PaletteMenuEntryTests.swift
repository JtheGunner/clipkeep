import Testing

@testable import ClipKnotCore

@Suite struct PaletteMenuEntryTests {
    @Test func allModulesOnOffersEveryPalette() {
        #expect(PaletteMenuEntry.available(isEnabled: { _ in true }) == PaletteMenuEntry.allCases)
    }

    @Test func switchedOffModulesHideTheirPalettes() {
        let entries = PaletteMenuEntry.available(isEnabled: { $0 != .snippets })
        #expect(entries == [.clipboard, .templates, .queue])
        let withoutTemplates = PaletteMenuEntry.available(isEnabled: { $0 != .templates })
        #expect(withoutTemplates == [.clipboard, .snippets, .queue])
    }

    @Test func clipboardAndQueueNeedNoModule() {
        #expect(PaletteMenuEntry.available(isEnabled: { _ in false }) == [.clipboard, .queue])
    }

    @Test func titlesAreDistinctFromTheMainWindowEntries() {
        for entry in PaletteMenuEntry.allCases {
            #expect(entry.title.hasPrefix("Suchpalette: "))
        }
    }

    @Test func shortcutsMatchThePaletteActions() {
        #expect(PaletteMenuEntry.clipboard.shortcutAction == .openPalette)
        #expect(PaletteMenuEntry.snippets.shortcutAction == .openSnippetPalette)
        #expect(PaletteMenuEntry.templates.shortcutAction == nil)
    }
}
