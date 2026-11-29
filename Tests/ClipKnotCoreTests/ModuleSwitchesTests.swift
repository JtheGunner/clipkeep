import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ModuleSwitchesTests {
    @Test func everyModuleIsOnByDefault() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let switches = try ModuleSwitches(settings: SettingsStore(database: try temp.open()))
        for module in AppModule.allCases { #expect(switches.isEnabled(module)) }
    }

    @Test func aChoiceSurvivesReopening() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try ModuleSwitches(settings: settings).setEnabled(false, for: .notes)
        let reopened = try ModuleSwitches(settings: settings)
        #expect(!reopened.isEnabled(.notes))
        #expect(reopened.isEnabled(.snippets))
    }

    @Test func aDamagedValueKeepsTheModuleOn() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set("maybe", for: "modules.templates.enabled")
        #expect(try ModuleSwitches(settings: settings).isEnabled(.templates))
    }

    @Test func observersHearRealChangesOnly() {
        let switches = ModuleSwitches()
        let calls = Counter()
        switches.observe { calls.add() }
        try? switches.setEnabled(true, for: .snippets)
        #expect(calls.value == 0)
        try? switches.setEnabled(false, for: .snippets)
        #expect(calls.value == 1)
    }

    @Test func switchingTheSnippetsModuleOffStopsCollection() throws {
        let control = SnippetCaptureControl(enabled: true)
        let switches = ModuleSwitches()
        control.modules = switches
        #expect(control.isEnabled)
        try switches.setEnabled(false, for: .snippets)
        #expect(!control.isEnabled)
        // The saved choice is untouched, so switching the module on again restores collection.
        #expect(control.isChosen)
        try switches.setEnabled(true, for: .snippets)
        #expect(control.isEnabled)
    }

    @Test func onlyModuleActionsAreTiedToAModule() {
        #expect(ShortcutAction.openSnippetPalette.module == .snippets)
        #expect(ShortcutAction.newNote.module == .notes)
        #expect(ShortcutAction.openPalette.module == nil)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func add() { lock.withLock { count += 1 } }
}
