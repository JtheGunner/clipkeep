import Observation

/// The single entry point for bringing the main window forward on a given area. The app delegate,
/// the menu-bar menu and the app menu all go through it.
@MainActor
public final class MainWindowCoordinator {
    public let state: MainWindowState

    /// Opens the window, or brings the existing one forward. Set by whoever owns the window.
    public var presentWindow: (() -> Void)?

    public init(state: MainWindowState) {
        self.state = state
    }

    /// Selects `area` first, so the window never flashes the previous area, then presents it.
    public func show(_ area: AppArea) {
        state.selectedArea = area
        presentWindow?()
    }
}
