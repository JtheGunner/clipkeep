/// How the app shows itself to the system: with a Dock icon and menu bar, or only as a menu-bar item.
public enum PresenceMode: Equatable, Sendable {
    /// Dock icon and application menu.
    case regular
    /// No Dock icon and no application menu; the status item stays.
    case accessory
}

/// What a request to quit does.
public enum QuitAction: Equatable, Sendable {
    /// Only the main window closes; capture keeps running.
    case closeWindow
    /// The app ends and its cleanup steps run.
    case terminate
}

/// Where a request to quit came from.
public enum QuitSource: Equatable, Sendable {
    /// The Cmd-Q shortcut of the application menu.
    case applicationMenuShortcut
    /// The "ClipKnot beenden" entry of the status menu.
    case statusMenu
}

/// The decisions behind background operation: the app lives in the menu bar and only shows a Dock
/// icon while its main window is open.
public enum BackgroundPresence {
    /// The Dock icon stays while the window is open, minimised windows included.
    public static func mode(isMainWindowOpen: Bool) -> PresenceMode {
        isMainWindowOpen ? .regular : .accessory
    }

    /// Only the status menu ends the app; the shortcut closes the window, or does nothing when no
    /// window is open (the shortcut is not reachable then anyway).
    public static func quitAction(from source: QuitSource) -> QuitAction {
        switch source {
        case .applicationMenuShortcut: .closeWindow
        case .statusMenu: .terminate
        }
    }
}
