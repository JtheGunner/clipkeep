import Foundation

/// Keeps the shortcut configuration in the settings table, as JSON keyed by action name.
public struct ShortcutStore: Sendable {
    static let key = "shortcuts.assignments"

    private let settings: SettingsStore

    public init(settings: SettingsStore) {
        self.settings = settings
    }

    /// The saved configuration, or the standard one when nothing was saved. Actions this version
    /// does not know are ignored; actions without a saved value keep their default. Throws
    /// `corruptSetting` when the value is not readable or breaks the rules (for example two
    /// actions on one combination).
    public func load() throws -> ShortcutConfiguration {
        guard let json = try settings.string(Self.key) else { return .standard }
        let decoded: [String: KeyShortcut]
        do {
            decoded = try JSONDecoder().decode([String: KeyShortcut].self, from: Data(json.utf8))
        } catch {
            throw CaptureControlError.corruptSetting(Self.key)
        }
        var chosen: [ShortcutAction: KeyShortcut] = [:]
        for (name, shortcut) in decoded {
            if let action = ShortcutAction(rawValue: name) { chosen[action] = shortcut }
        }
        do {
            return try ShortcutConfiguration(chosen: chosen)
        } catch {
            throw CaptureControlError.corruptSetting(Self.key)
        }
    }

    /// The saved configuration, or the standard one (reported to `onError`) when it cannot be read.
    public func loadOrStandard(onError: (Error) -> Void) -> ShortcutConfiguration {
        do {
            return try load()
        } catch {
            onError(error)
            return .standard
        }
    }

    public func save(_ configuration: ShortcutConfiguration) throws {
        let named = Dictionary(
            uniqueKeysWithValues: configuration.assignments.map { ($0.key.rawValue, $0.value) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(named), as: UTF8.self)
        try settings.set(json, for: Self.key)
    }
}
