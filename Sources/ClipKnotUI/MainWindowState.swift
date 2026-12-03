import Foundation
import Observation

/// What the main window remembers between launches: the selected sidebar area and the selected
/// pane of the settings.
@MainActor
@Observable
public final class MainWindowState {
    public static let selectedAreaKey = "mainWindow.selectedArea"
    public static let selectedSettingsPaneKey = "mainWindow.selectedSettingsPane"

    private let defaults: UserDefaults
    private var history: NavigationHistory
    /// Set while back or forward moves the selection, so the move is not recorded as a visit.
    private var isTraversingHistory = false

    /// The area shown in the detail pane. Every change is written through to `defaults`, and
    /// every change to another area is recorded in the navigation history.
    public var selectedArea: AppArea {
        didSet {
            defaults.set(selectedArea.rawValue, forKey: Self.selectedAreaKey)
            guard !isTraversingHistory, oldValue != selectedArea else { return }
            history.record(selectedArea)
        }
    }

    /// The pane shown in the settings area, written through to `defaults`.
    public var selectedSettingsPane: SettingsPane {
        didSet {
            defaults.set(selectedSettingsPane.rawValue, forKey: Self.selectedSettingsPaneKey)
        }
    }

    /// An unreadable stored value (another version, a corrupted default) opens the default area
    /// or the general pane.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let restoredArea =
            defaults.string(forKey: Self.selectedAreaKey).flatMap(AppArea.init(rawValue:))
            ?? .default
        selectedArea = restoredArea
        selectedSettingsPane =
            defaults.string(forKey: Self.selectedSettingsPaneKey)
            .flatMap(SettingsPane.init(rawValue:)) ?? .general
        history = NavigationHistory(startingAt: restoredArea)
    }

    /// Whether an earlier visit to an area in `available` exists.
    public func canGoBack(available: [AppArea]) -> Bool { history.canGoBack(available: available) }

    /// Whether a later visit to an area in `available` exists.
    public func canGoForward(available: [AppArea]) -> Bool {
        history.canGoForward(available: available)
    }

    /// Selects the nearest earlier visit that is in `available`; does nothing without one.
    public func goBack(available: [AppArea]) {
        traverse { $0.moveBack(available: available) }
    }

    /// Selects the nearest later visit that is in `available`; does nothing without one.
    public func goForward(available: [AppArea]) {
        traverse { $0.moveForward(available: available) }
    }

    private func traverse(_ move: (inout NavigationHistory) -> AppArea?) {
        isTraversingHistory = true
        defer { isTraversingHistory = false }
        guard let target = move(&history) else { return }
        selectedArea = target
    }

    /// Moves to the default area when the selected one is no longer offered.
    public func leaveUnavailableArea(in available: [AppArea]) {
        guard !available.contains(selectedArea) else { return }
        selectedArea = .default
    }
}
