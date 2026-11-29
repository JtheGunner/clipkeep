import Foundation

/// Whether the text in captured images is recognised. On unless the user switched it off; the
/// choice is kept in the settings table. Every change starts a new generation, so work that began
/// before the change can tell that its result is no longer wanted. Safe to use from any thread.
public final class ImageTextControl: @unchecked Sendable {
    static let key = "ocr.enabled"

    private let settings: SettingsStore?
    private let lock = NSLock()
    private var enabled: Bool
    private var changes = 0

    /// Loads the saved choice. A value that is neither "0" nor "1" throws.
    public init(settings: SettingsStore) throws {
        self.settings = settings
        switch try settings.string(Self.key) {
        case nil, "1": enabled = true
        case "0": enabled = false
        case .some: throw CaptureControlError.corruptSetting(Self.key)
        }
    }

    /// Loads the saved choice, or the default (on) when it cannot be read.
    public static func loadOrDefault(
        settings: SettingsStore, onError: (Error) -> Void
    ) -> ImageTextControl {
        do {
            return try ImageTextControl(settings: settings)
        } catch {
            onError(error)
            return ImageTextControl()
        }
    }

    /// In-memory control without persistence, for tests and previews.
    public init(isEnabled: Bool = true) {
        settings = nil
        enabled = isEnabled
    }

    public var isEnabled: Bool { lock.withLock { enabled } }

    /// Changes whenever the choice is set, even to the same value.
    public var generation: Int { lock.withLock { changes } }

    /// Saves first; if saving fails the current state stays and the error is thrown.
    public func setEnabled(_ value: Bool) throws {
        try settings?.set(value, for: Self.key)
        lock.withLock {
            enabled = value
            changes += 1
        }
    }
}
