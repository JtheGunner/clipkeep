import ClipKnotCore
import Testing

@testable import ClipKnotUI

@Suite struct SettingsPaneTests {
    @Test func theSidebarListsGeneralTheClipboardAndEveryModule() {
        #expect(
            SettingsPane.allCases.map(\.title) == [
                "Allgemein", "Zwischenablage", "Snippets", "Notizen", "Pasteboards", "Vorlagen",
            ])
    }

    @Test func everyModuleHasExactlyOnePane() {
        #expect(SettingsPane.allCases.compactMap(\.module) == AppModule.allCases)
        #expect(SettingsPane.general.module == nil)
        #expect(SettingsPane.clipboard.module == nil)
    }

    @Test func theGeneralPaneHoldsTheAppWideSections() {
        #expect(
            SettingsPane.general.sections == [
                .start, .notifications, .tools, .appearance, .permissions, .scriptInterface,
                .textImport, .dataTransfer,
            ])
    }

    @Test func theClipboardPaneHoldsTheCaptureAndPrivacySections() {
        #expect(
            SettingsPane.clipboard.sections == [
                .paste, .capture, .retention, .ignoring, .secrets, .bitwarden,
            ])
    }

    @Test func theModulePanesHoldTheirOwnOptions() {
        #expect(SettingsPane.snippets.sections == [.snippetCapture])
        #expect(SettingsPane.notes.sections == [.noteColors])
        #expect(SettingsPane.pasteboards.sections.isEmpty)
        #expect(SettingsPane.templates.sections.isEmpty)
    }

    @Test func everySectionIsOnExactlyOnePane() {
        let placed = SettingsPane.allCases.flatMap(\.sections)
        #expect(placed.count == SettingsSection.allCases.count)
        #expect(Set(placed) == Set(SettingsSection.allCases))
    }

    @Test func theOptionsOfASwitchedOffModuleAreDisabled() {
        for pane in SettingsPane.allCases {
            guard let module = pane.module else { continue }
            let others = Set(AppModule.allCases).subtracting([module])
            #expect(!pane.areOptionsEnabled(modules: others))
            #expect(pane.areOptionsEnabled(modules: [module]))
        }
    }

    @Test func theGeneralAndClipboardOptionsNeverDependOnAModule() {
        #expect(SettingsPane.general.areOptionsEnabled(modules: []))
        #expect(SettingsPane.clipboard.areOptionsEnabled(modules: []))
    }

    @Test func eachPaneShowsTheIconOfItsArea() {
        #expect(
            SettingsPane.allCases.map(\.area) == [
                .settings, .clipboard, .snippets, .notes, .pasteboards, .templates,
            ])
    }
}
