import Observation

/// The single entry point for bringing the main window forward on a given area. The app delegate,
/// the menu-bar menu and the app menu all go through it.
@MainActor
public final class MainWindowCoordinator {
    public let state: MainWindowState
    /// Whether the database is open; the app delegate reports it once the background open ends.
    public let services: AppServicesModel

    /// Opens the window, or brings the existing one forward. Set by whoever owns the window.
    public var presentWindow: (() -> Void)?
    /// Closes the window if one is open. Set by whoever owns the window.
    public var dismissWindow: (() -> Void)?

    public init(state: MainWindowState, services: AppServicesModel = AppServicesModel()) {
        self.state = state
        self.services = services
    }

    /// The title a freshly made window starts with, before SwiftUI delivers the navigation title.
    public var windowTitle: String { state.selectedArea.title }

    /// Selects`area` first, so the window never flashes the previous area, then presents it.
    public func show(_ area: AppArea) {
        state.selectedArea = area
        presentWindow?()
    }

    /// Opens the settings on `pane`, for entries that point at one of its sections.
    public func showSettings(_ pane: SettingsPane) {
        state.selectedSettingsPane = pane
        show(.settings)
    }

    /// Whether an earlier area is reachable. The history lives as long as the coordinator, so it
    /// survives closing and reopening the window.
    public var canGoBack: Bool { state.canGoBack(available: services.availableAreas) }

    /// Whether a later area is reachable.
    public var canGoForward: Bool { state.canGoForward(available: services.availableAreas) }

    /// Returns to the previous available area; areas that are switched off are skipped.
    public func goBack() { state.goBack(available: services.availableAreas) }

    /// Moves on to the next available area; areas that are switched off are skipped.
    public func goForward() { state.goForward(available: services.availableAreas) }
}
