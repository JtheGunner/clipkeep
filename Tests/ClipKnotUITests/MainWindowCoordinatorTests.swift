import Foundation
import Testing

@testable import ClipKnotUI

@MainActor
@Suite struct MainWindowCoordinatorTests {
    private static func makeCoordinator() -> MainWindowCoordinator {
        let suiteName = "MainWindowCoordinatorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return MainWindowCoordinator(state: MainWindowState(defaults: defaults))
    }

    @Test func showSelectsAreaAndPresents() {
        let coordinator = Self.makeCoordinator()
        var presented = 0
        coordinator.presentWindow = { presented += 1 }
        coordinator.show(.notes)
        #expect(presented == 1)
        #expect(coordinator.state.selectedArea == .notes)
    }

    @Test func showWithoutPresenterOnlySelects() {
        let coordinator = Self.makeCoordinator()
        coordinator.show(.settings)
        #expect(coordinator.state.selectedArea == .settings)
    }

    @Test func showSelectsBeforePresenting() {
        let coordinator = Self.makeCoordinator()
        var areaWhenPresented: AppArea?
        coordinator.presentWindow = { areaWhenPresented = coordinator.state.selectedArea }
        coordinator.show(.pasteboards)
        #expect(areaWhenPresented == .pasteboards)
    }

    @Test func showingASettingsPaneSelectsItBeforePresenting() {
        let coordinator = Self.makeCoordinator()
        coordinator.state.selectedSettingsPane = .notes
        var shown: (AppArea, SettingsPane)?
        coordinator.presentWindow = {
            shown = (coordinator.state.selectedArea, coordinator.state.selectedSettingsPane)
        }
        coordinator.showSettings(.general)
        #expect(shown?.0 == .settings)
        #expect(shown?.1 == .general)
    }

    @Test func showingTheSettingsAreaKeepsTheLastPane() {
        let coordinator = Self.makeCoordinator()
        coordinator.state.selectedSettingsPane = .snippets
        coordinator.show(.settings)
        #expect(coordinator.state.selectedSettingsPane == .snippets)
    }

    @Test(arguments: [
        (AppArea.clipboard, "Zwischenablage"),
        (.snippets, "Snippets"),
        (.templates, "Templates"),
        (.pasteboards, "Pasteboards"),
        (.notes, "Notizen"),
        (.settings, "Einstellungen"),
    ])
    func windowTitleIsAvailableBeforeTheWindowRenders(area: AppArea, title: String) {
        let coordinator = Self.makeCoordinator()
        var titleWhenPresented: String?
        coordinator.presentWindow = { titleWhenPresented = coordinator.windowTitle }
        coordinator.show(area)
        #expect(titleWhenPresented == title)
    }

    @Test func freshCoordinatorCannotNavigate() {
        let coordinator = Self.makeCoordinator()
        #expect(!coordinator.canGoBack)
        #expect(!coordinator.canGoForward)
    }

    @Test func backAndForwardSelectAndPersistWithoutRecording() {
        let suiteName = "MainWindowCoordinatorTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let coordinator = MainWindowCoordinator(state: MainWindowState(defaults: defaults))
        coordinator.show(.notes)
        coordinator.show(.settings)
        coordinator.goBack()
        #expect(coordinator.state.selectedArea == .notes)
        #expect(defaults.string(forKey: MainWindowState.selectedAreaKey) == AppArea.notes.rawValue)
        #expect(coordinator.canGoBack)
        #expect(coordinator.canGoForward)
        coordinator.goForward()
        #expect(coordinator.state.selectedArea == .settings)
        #expect(
            defaults.string(forKey: MainWindowState.selectedAreaKey) == AppArea.settings.rawValue)
        coordinator.goBack()
        coordinator.goBack()
        #expect(coordinator.state.selectedArea == .clipboard)
        #expect(!coordinator.canGoBack)
    }

    @Test func showRecordsAVisit() {
        let coordinator = Self.makeCoordinator()
        coordinator.show(.pasteboards)
        #expect(coordinator.canGoBack)
        coordinator.goBack()
        #expect(coordinator.state.selectedArea == .clipboard)
    }

    @Test func showingTheCurrentAreaAgainRecordsNothing() {
        let coordinator = Self.makeCoordinator()
        coordinator.show(.clipboard)
        #expect(!coordinator.canGoBack)
    }
}
