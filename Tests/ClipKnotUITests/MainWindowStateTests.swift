import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct MainWindowStateTests {
    /// A defaults domain that exists only for one test.
    private static func makeDefaults() -> UserDefaults {
        let suiteName = "MainWindowStateTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    @Test func startsOnDefaultArea() {
        let state = MainWindowState(defaults: Self.makeDefaults())
        #expect(state.selectedArea == .clipboard)
    }

    @Test func selectionIsPersisted() {
        let defaults = Self.makeDefaults()
        MainWindowState(defaults: defaults).selectedArea = .templates
        #expect(MainWindowState(defaults: defaults).selectedArea == .templates)
    }

    @Test func theStoredImportAreaOfAnOlderVersionOpensTheDefault() {
        let defaults = Self.makeDefaults()
        defaults.set("import", forKey: MainWindowState.selectedAreaKey)
        #expect(MainWindowState(defaults: defaults).selectedArea == .clipboard)
    }

    @Test func anUnavailableAreaIsLeftForTheDefault() {
        let state = MainWindowState(defaults: Self.makeDefaults())
        state.selectedArea = .notes
        state.leaveUnavailableArea(in: [.clipboard, .settings])
        #expect(state.selectedArea == .clipboard)
    }

    @Test func anAvailableAreaStaysSelected() {
        let state = MainWindowState(defaults: Self.makeDefaults())
        state.selectedArea = .notes
        state.leaveUnavailableArea(in: AppArea.allCases)
        #expect(state.selectedArea == .notes)
    }

    @Test func unknownStoredValueFallsBack() {
        let defaults = Self.makeDefaults()
        defaults.set("future", forKey: MainWindowState.selectedAreaKey)
        #expect(MainWindowState(defaults: defaults).selectedArea == .clipboard)
    }

    @Test func initDoesNotWrite() {
        let defaults = Self.makeDefaults()
        _ = MainWindowState(defaults: defaults)
        #expect(defaults.object(forKey: MainWindowState.selectedAreaKey) == nil)
    }
}
