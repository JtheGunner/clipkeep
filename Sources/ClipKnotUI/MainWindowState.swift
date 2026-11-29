import Foundation
import Observation

/// What the main window remembers between launches: the selected sidebar area.
@MainActor
@Observable
public final class MainWindowState {
    public static let selectedAreaKey = "mainWindow.selectedArea"

    private let defaults: UserDefaults

    /// The area shown in the detail pane. Every change is written through to `defaults`.
    public var selectedArea: AppArea {
        didSet { defaults.set(selectedArea.rawValue, forKey: Self.selectedAreaKey) }
    }

    /// An unreadable stored value (another version, a corrupted default) opens the default area.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedArea =
            defaults.string(forKey: Self.selectedAreaKey).flatMap(AppArea.init(rawValue:))
            ?? .default
    }

    /// Moves to the default area when the selected one is no longer offered.
    public func leaveUnavailableArea(in available: [AppArea]) {
        guard !available.contains(selectedArea) else { return }
        selectedArea = .default
    }
}
