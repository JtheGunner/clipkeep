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
}
