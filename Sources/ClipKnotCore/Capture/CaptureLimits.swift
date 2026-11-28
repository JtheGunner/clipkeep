import Foundation

/// The capture settings the user can change at runtime: whether surrounding whitespace is
/// trimmed and the shortest and longest text that is kept. Saved in the settings table; a
/// missing, unreadable or out of range value falls back to its default on its own. Safe to use
/// from any thread.
public final class CaptureLimits: @unchecked Sendable {
    static let trimKey = "capture.trimWhitespace"
    static let minimumKey = "capture.minimumLength"
    static let maximumKey = "capture.maximumLength"
    /// Upper bound for a stored length; larger values are treated as corrupt.
    static let largestLength = 100_000_000
    static let maximumImageBytesKey = "capture.maximumImageBytes"
    /// Upper bound for a stored image size; larger values are treated as corrupt.
    static let largestImageBytes = 1_000_000_000

    private let settings: SettingsStore?
    private let lock = NSLock()
    private var trims: Bool
    private var minimum: Int
    private var maximum: Int
    private var maximumImage: Int

    /// Loads the saved values. Only a failing database read throws.
    public init(settings: SettingsStore) throws {
        self.settings = settings
        let defaults = CaptureConfiguration()
        trims = try settings.string(Self.trimKey) == "0" ? false : defaults.trimsWhitespace
        minimum = try Self.length(Self.minimumKey, in: settings) ?? defaults.minimumLength
        maximum = try Self.length(Self.maximumKey, in: settings) ?? defaults.maximumLength
        maximumImage =
            try settings.string(Self.maximumImageBytesKey).flatMap(Int.init).flatMap {
                (1...Self.largestImageBytes).contains($0) ? $0 : nil
            } ?? defaults.maximumImageBytes
    }

    private static func length(_ key: String, in settings: SettingsStore) throws -> Int? {
        guard let value = try settings.string(key).flatMap(Int.init) else { return nil }
        return (1...largestLength).contains(value) ? value : nil
    }

    /// Loads the saved values, or the defaults when the database cannot be read.
    public static func loadOrDefault(
        settings: SettingsStore, onError: (Error) -> Void
    ) -> CaptureLimits {
        do {
            return try CaptureLimits(settings: settings)
        } catch {
            onError(error)
            return CaptureLimits()
        }
    }

    /// In-memory limits without persistence, for tests and previews.
    public init(
        trimsWhitespace: Bool = true, minimumLength: Int = 2, maximumLength: Int = 1_000_000,
        maximumImageBytes: Int = CaptureConfiguration.defaultMaximumImageBytes
    ) {
        settings = nil
        trims = trimsWhitespace
        minimum = minimumLength
        maximum = maximumLength
        maximumImage = maximumImageBytes
    }

    public var trimsWhitespace: Bool { lock.withLock { trims } }
    public var minimumLength: Int { lock.withLock { minimum } }
    /// Never below the minimum.
    public var maximumLength: Int { lock.withLock { max(maximum, minimum) } }
    /// Largest image, in bytes, that is stored.
    public var maximumImageBytes: Int { lock.withLock { maximumImage } }

    /// Saves first; if saving fails the current value stays and the error is thrown.
    public func setTrimsWhitespace(_ value: Bool) throws {
        try settings?.set(value, for: Self.trimKey)
        lock.withLock { trims = value }
    }

    /// Values outside 1 to the largest length are clamped.
    public func setMinimumLength(_ value: Int) throws {
        let clamped = min(max(value, 1), Self.largestLength)
        try settings?.set(String(clamped), for: Self.minimumKey)
        lock.withLock { minimum = clamped }
    }

    /// Values outside 1 to the largest length are clamped; below the minimum it counts as the
    /// minimum.
    public func setMaximumLength(_ value: Int) throws {
        let clamped = min(max(value, 1), Self.largestLength)
        try settings?.set(String(clamped), for: Self.maximumKey)
        lock.withLock { maximum = clamped }
    }

    /// Values outside 1 to the largest image size are clamped.
    public func setMaximumImageBytes(_ value: Int) throws {
        let clamped = min(max(value, 1), Self.largestImageBytes)
        try settings?.set(String(clamped), for: Self.maximumImageBytesKey)
        lock.withLock { maximumImage = clamped }
    }

    /// `configuration` with the current limits applied.
    func applied(to configuration: CaptureConfiguration) -> CaptureConfiguration {
        CaptureConfiguration(
            blockedBundleIDs: configuration.blockedBundleIDs, minimumLength: minimumLength,
            maximumLength: maximumLength, trimsWhitespace: trimsWhitespace,
            maximumImageBytes: maximumImageBytes)
    }
}
