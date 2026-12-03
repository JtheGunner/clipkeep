import Foundation

/// Whether copy actions are confirmed with a notification. It is on until the user turns it off;
/// the choice is kept in the settings table. Safe to use from any thread.
public final class CopyNotificationControl: @unchecked Sendable {
    private static let settingsKey = "copyNotification.enabled"

    private let settings: SettingsStore?
    private let lock = NSLock()
    private var on: Bool

    /// Loads the saved choice. Only a stored `"0"` means off: a missing or damaged value keeps
    /// the default.
    public init(settings: SettingsStore) throws {
        self.settings = settings
        on = try settings.string(Self.settingsKey) != "0"
    }

    /// An in-memory switch without persistence, for tests and previews.
    public init(isOn: Bool = true) {
        settings = nil
        on = isOn
    }

    /// The default (on) when the saved choice cannot be read; `onError` gets the failure.
    public static func loadOrOn(
        settings: SettingsStore, onError: (Error) -> Void
    ) -> CopyNotificationControl {
        do {
            return try CopyNotificationControl(settings: settings)
        } catch {
            onError(error)
            return CopyNotificationControl()
        }
    }

    public var isOn: Bool {
        lock.withLock { on }
    }

    /// Saves the choice first; if saving fails the current state stays and the error is thrown.
    public func setOn(_ value: Bool) throws {
        try settings?.set(value, for: Self.settingsKey)
        lock.withLock { on = value }
    }
}
