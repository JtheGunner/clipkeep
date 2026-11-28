import Foundation

/// Persists the `AppearanceSettings` in the settings table. Unknown or missing values fall back to
/// the standard, so a damaged or newer setting never breaks the windows.
public struct AppearanceStore: Sendable {
    enum Key {
        static let accent = "appearance.accent"
        static let textSize = "appearance.textSize"
        static let density = "appearance.density"
        static let mode = "appearance.mode"
    }

    private let settings: SettingsStore

    public init(settings: SettingsStore) {
        self.settings = settings
    }

    public func load() throws -> AppearanceSettings {
        let standard = AppearanceSettings.standard
        return AppearanceSettings(
            accent: try value(Key.accent) ?? standard.accent,
            textSize: try value(Key.textSize) ?? standard.textSize,
            density: try value(Key.density) ?? standard.density,
            mode: try value(Key.mode) ?? standard.mode)
    }

    public func save(_ appearance: AppearanceSettings) throws {
        try settings.set(appearance.accent.rawValue, for: Key.accent)
        try settings.set(appearance.textSize.rawValue, for: Key.textSize)
        try settings.set(appearance.density.rawValue, for: Key.density)
        try settings.set(appearance.mode.rawValue, for: Key.mode)
    }

    /// Restores the standard and returns it.
    @discardableResult
    public func reset() throws -> AppearanceSettings {
        try save(.standard)
        return .standard
    }

    private func value<T: RawRepresentable>(_ key: String) throws -> T?
    where T.RawValue == String {
        try settings.string(key).flatMap(T.init(rawValue:))
    }
}
