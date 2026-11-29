import AppKit
import ClipKnotCore
import ClipKnotUI

/// Builds the application menu bar (App, Edit, View, Window) that a regular app shows while it is
/// active. The menu-bar icon's own menu is separate and lives in `StatusItemController`.
@MainActor
final class MainMenuController: NSObject, NSMenuItemValidation {
    private let coordinator: MainWindowCoordinator
    private let viewMenu = NSMenu(title: "Darstellung")

    init(coordinator: MainWindowCoordinator) {
        self.coordinator = coordinator
    }

    func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()
        for submenu in [makeAppMenu(), makeEditMenu(), makeViewMenu(), makeWindowMenu()] {
            let item = NSMenuItem()
            item.submenu = submenu
            mainMenu.addItem(item)
        }
        followAvailableAreas()
        return mainMenu
    }

    /// The area items follow the modules: switching one off removes its item at once.
    private func followAvailableAreas() {
        withObservationTracking {
            _ = coordinator.services.availableAreas
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.fillViewMenu()
                self?.followAvailableAreas()
            }
        }
    }

    private func makeAppMenu() -> NSMenu {
        let name = AppInfo.name
        let menu = NSMenu(title: name)
        menu.addItem(
            withTitle: "Über \(name)",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        let settings = NSMenuItem(
            title: "Einstellungen …", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "\(name) ausblenden", action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h")
        let hideOthers = menu.addItem(
            withTitle: "Andere ausblenden",
            action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(
            withTitle: "Alle einblenden",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: "")
        menu.addItem(.separator())
        // Cmd-Q only closes the window; ending the app is the status menu's "ClipKnot beenden".
        let close = menu.addItem(
            withTitle: "Fenster schließen", action: #selector(closeMainWindow), keyEquivalent: "q")
        close.target = self
        return menu
    }

    @objc private func closeMainWindow() {
        guard BackgroundPresence.quitAction(from: .applicationMenuShortcut) == .closeWindow
        else { return }
        coordinator.dismissWindow?()
    }

    /// Text fields in the window need the standard editing commands.
    private func makeEditMenu() -> NSMenu {
        let menu = NSMenu(title: "Bearbeiten")
        menu.addItem(withTitle: "Widerrufen", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = menu.addItem(
            withTitle: "Wiederholen", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Ausschneiden", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Kopieren", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(
            withTitle: "Einsetzen", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(
            withTitle: "Alles auswählen", action: #selector(NSText.selectAll(_:)),
            keyEquivalent: "a")
        return menu
    }

    private func makeViewMenu() -> NSMenu {
        fillViewMenu()
        return viewMenu
    }

    private func fillViewMenu() {
        let menu = viewMenu
        menu.removeAllItems()
        menu.addItem(
            withTitle: "Seitenleiste ein- oder ausblenden",
            action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "s"
        ).keyEquivalentModifierMask = [.command, .control]
        menu.addItem(.separator())
        for (title, action, key) in [
            ("Zurück", #selector(goBack), "["), ("Vor", #selector(goForward), "]"),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for (index, area) in coordinator.services.availableAreas.enumerated() {
            let item = NSMenuItem(
                title: area.title, action: #selector(showArea(_:)), keyEquivalent: "\(index + 1)")
            item.target = self
            item.representedObject = area.rawValue
            menu.addItem(item)
        }
    }

    private func makeWindowMenu() -> NSMenu {
        let menu = NSMenu(title: "Fenster")
        menu.addItem(
            withTitle: "Im Dock ablegen", action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m")
        menu.addItem(
            withTitle: "Schließen", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"
        )
        NSApp.windowsMenu = menu
        return menu
    }

    @objc private func showSettings() {
        coordinator.show(.settings)
    }

    @objc private func goBack() {
        coordinator.goBack()
    }

    @objc private func goForward() {
        coordinator.goForward()
    }

    @objc private func showArea(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
            let area = AppArea(rawValue: rawValue)
        else { return }
        coordinator.show(area)
    }

    /// Back and forward are only enabled with a target. Their key equivalents are menu items, so
    /// they also work while a text field has focus.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(goBack): coordinator.canGoBack
        case #selector(goForward): coordinator.canGoForward
        default: true
        }
    }
}
