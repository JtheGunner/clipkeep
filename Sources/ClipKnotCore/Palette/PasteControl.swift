import Foundation

/// Whether the previous clipboard content is put back after an entry was pasted. Off unless the
/// user switched it on; the choice is kept in the settings table. Safe to use from any thread.
public final class PasteControl: @unchecked Sendable {
    private static let restoreKey = "paste.restoreClipboard"

    private let settings: SettingsStore?
    private let lock = NSLock()
    private var restores: Bool

    /// Loads the saved choice. A value that is neither "0" nor "1" throws.
    public init(settings: SettingsStore) throws {
        self.settings = settings
        switch try settings.string(Self.restoreKey) {
        case nil, "0": restores = false
        case "1": restores = true
        case .some: throw CaptureControlError.corruptSetting(Self.restoreKey)
        }
    }

    /// Loads the saved choice, or falls back to "do not restore" when it cannot be read.
    public static func loadOrDefault(
        settings: SettingsStore, onError: (Error) -> Void
    ) -> PasteControl {
        do {
            return try PasteControl(settings: settings)
        } catch {
            onError(error)
            return PasteControl(restoresClipboard: false)
        }
    }

    /// In-memory control without persistence, for tests and previews.
    public init(restoresClipboard: Bool = false) {
        settings = nil
        restores = restoresClipboard
    }

    public var restoresClipboard: Bool { lock.withLock { restores } }

    /// Saves the choice first; if saving fails the current state stays and the error is thrown.
    public func setRestoresClipboard(_ value: Bool) throws {
        try settings?.set(value, for: Self.restoreKey)
        lock.withLock { restores = value }
    }
}
