import Foundation

/// How the palette pastes: whether the previous clipboard content is put back afterwards (off
/// unless the user switched it on) and whether it suggests what to paste next (on unless the
/// user switched it off). The choices are kept in the settings table. Safe to use from any thread.
public final class PasteControl: @unchecked Sendable {
    private static let restoreKey = "paste.restoreClipboard"
    private static let suggestKey = "paste.suggestNext"

    private let settings: SettingsStore?
    private let lock = NSLock()
    private var restores: Bool
    private var suggests: Bool

    /// Loads the saved choices. A value that is neither "0" nor "1" throws.
    public init(settings: SettingsStore) throws {
        self.settings = settings
        switch try settings.string(Self.restoreKey) {
        case nil, "0": restores = false
        case "1": restores = true
        case .some: throw CaptureControlError.corruptSetting(Self.restoreKey)
        }
        switch try settings.string(Self.suggestKey) {
        case nil, "1": suggests = true
        case "0": suggests = false
        case .some: throw CaptureControlError.corruptSetting(Self.suggestKey)
        }
    }

    /// Loads the saved choices, or falls back to the defaults ("do not restore", "suggest") when
    /// they cannot be read.
    public static func loadOrDefault(
        settings: SettingsStore, onError: (Error) -> Void
    ) -> PasteControl {
        do {
            return try PasteControl(settings: settings)
        } catch {
            onError(error)
            return PasteControl(restoresClipboard: false, suggestsNextPaste: true)
        }
    }

    /// In-memory control without persistence, for tests and previews.
    public init(restoresClipboard: Bool = false, suggestsNextPaste: Bool = true) {
        settings = nil
        restores = restoresClipboard
        suggests = suggestsNextPaste
    }

    public var restoresClipboard: Bool { lock.withLock { restores } }

    /// Saves the choice first; if saving fails the current state stays and the error is thrown.
    public func setRestoresClipboard(_ value: Bool) throws {
        try settings?.set(value, for: Self.restoreKey)
        lock.withLock { restores = value }
    }

    /// Whether the palette suggests entries when it opens and logs what was pasted for that.
    public var suggestsNextPaste: Bool { lock.withLock { suggests } }

    /// Saves the choice first; if saving fails the current state stays and the error is thrown.
    public func setSuggestsNextPaste(_ value: Bool) throws {
        try settings?.set(value, for: Self.suggestKey)
        lock.withLock { suggests = value }
    }
}
