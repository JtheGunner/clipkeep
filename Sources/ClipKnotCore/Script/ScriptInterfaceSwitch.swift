import Foundation

/// Whether the scriptable interface is switched on. It is off until the user turns it on; the
/// choice is kept in the settings table. Safe to use from any thread.
public final class ScriptInterfaceSwitch: @unchecked Sendable {
    static let settingsKey = "scriptInterface.enabled"

    private let settings: SettingsStore?
    private let lock = NSLock()
    private var on: Bool
    private var observers: [@Sendable () -> Void] = []

    /// Loads the saved choice. Only a stored `"1"` means on: a missing or damaged value keeps the
    /// interface closed rather than opening it because of a setting.
    public init(settings: SettingsStore) throws {
        self.settings = settings
        on = try settings.string(Self.settingsKey) == "1"
    }

    /// An in-memory switch without persistence, for tests and previews.
    public init(isOn: Bool = false) {
        settings = nil
        on = isOn
    }

    public var isOn: Bool {
        lock.withLock { on }
    }

    /// Saves the choice first; if saving fails the current state stays and the error is thrown.
    /// Observers are told after a real change, on the calling thread.
    public func setOn(_ value: Bool) throws {
        guard isOn != value else { return }
        try settings?.set(value, for: Self.settingsKey)
        let toNotify: [@Sendable () -> Void] = lock.withLock {
            on = value
            return observers
        }
        for observer in toNotify { observer() }
    }

    /// Runs `observer` after every change of the switch.
    public func observe(_ observer: @escaping @Sendable () -> Void) {
        lock.withLock { observers.append(observer) }
    }
}
