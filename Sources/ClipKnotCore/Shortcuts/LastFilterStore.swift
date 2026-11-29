import Foundation

/// The filter the user pasted through most recently, for the shortcut that pastes the current
/// entry with it. Kept in the settings table so it survives a restart. Safe to use from any
/// thread.
public final class LastFilterStore: @unchecked Sendable {
    private static let key = "paste.lastFilter"

    private let settings: SettingsStore?
    private let lock = NSLock()
    private var last: LastFilter?

    /// Loads the saved filter. A name that no filter has any more counts as none.
    public init(settings: SettingsStore) throws {
        self.settings = settings
        last = try settings.string(Self.key).flatMap(LastFilter.init(storageValue:))
    }

    /// In-memory store without persistence, for tests and previews.
    public init(filter: LastFilter? = nil) {
        settings = nil
        last = filter
    }

    /// Loads the saved filter, or starts without one when it cannot be read.
    public static func loadOrEmpty(
        settings: SettingsStore, onError: (Error) -> Void
    ) -> LastFilterStore {
        do {
            return try LastFilterStore(settings: settings)
        } catch {
            onError(error)
            return LastFilterStore()
        }
    }

    public var filter: LastFilter? { lock.withLock { last } }

    /// Saves the filter first; if saving fails the current one stays and the error is thrown.
    public func record(_ filter: LastFilter) throws {
        try settings?.set(filter.storageValue, for: Self.key)
        lock.withLock { last = filter }
    }
}
