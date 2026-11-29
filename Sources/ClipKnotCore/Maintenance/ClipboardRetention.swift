import Foundation

/// How long clipboard history entries are kept after their last copy.
public enum RetentionPeriod: String, Sendable, CaseIterable {
    case forever
    case days30 = "30"
    case days90 = "90"
    case days365 = "365"

    /// The number of days, or `nil` for "forever".
    public var days: Double? {
        switch self {
        case .forever: nil
        case .days30: 30
        case .days90: 90
        case .days365: 365
        }
    }
}

/// What happened when a retention period was chosen.
public enum RetentionChange: Sendable, Equatable {
    /// The period is saved and in effect.
    case applied
    /// Nothing was saved: the period would delete this many entries and was never confirmed.
    case needsConfirmation(affected: Int)
}

/// The "Aufbewahrung" setting: after how many days unprotected clipboard history entries are deleted by
/// the background maintenance. Forever by default. Saved in the settings table; a missing or
/// unreadable value falls back to forever on its own. Safe to use from any thread.
///
/// Confirmation rule: choosing a finite period asks first, with the number of entries it would
/// delete right now, unless that number is zero or this very period was confirmed before.
/// A confirmation is remembered per period and survives choosing "forever" in between.
/// Maintenance only deletes for a period that is in effect, so nothing is removed unasked.
public final class ClipboardRetention: @unchecked Sendable {
    static let periodKey = "retention.period"
    static let confirmedKey = "retention.confirmedPeriods"

    private let settings: SettingsStore?
    private let database: Database?
    private let lock = NSLock()
    private var current: RetentionPeriod
    private var confirmed: Set<RetentionPeriod>

    /// Loads the saved values. Only a failing database read throws.
    public init(settings: SettingsStore, database: Database) throws {
        self.settings = settings
        self.database = database
        current = try settings.string(Self.periodKey).flatMap(RetentionPeriod.init) ?? .forever
        let saved = try settings.string(Self.confirmedKey) ?? ""
        confirmed = Set(
            saved.split(separator: ",").compactMap { RetentionPeriod(rawValue: String($0)) })
    }

    /// Loads the saved values, or "forever" when the database cannot be read.
    public static func loadOrDefault(
        settings: SettingsStore, database: Database, onError: (Error) -> Void
    ) -> ClipboardRetention {
        do {
            return try ClipboardRetention(settings: settings, database: database)
        } catch {
            onError(error)
            return ClipboardRetention()
        }
    }

    /// In-memory retention without persistence, for tests and previews. Without a database
    /// every choice counts zero entries and is applied at once.
    public init(period: RetentionPeriod = .forever) {
        settings = nil
        database = nil
        current = period
        confirmed = []
    }

    public var period: RetentionPeriod { lock.withLock { current } }

    /// Chooses a period. Returns `.needsConfirmation` without saving when it would delete
    /// entries and was never confirmed; call `confirm(_:)` after the user agreed.
    public func choose(_ period: RetentionPeriod, now: Date = Date()) throws -> RetentionChange {
        if let days = period.days, !lock.withLock({ confirmed.contains(period) }) {
            let affected = try affectedCount(olderThanDays: days, now: now)
            if affected > 0 { return .needsConfirmation(affected: affected) }
        }
        try save(period)
        return .applied
    }

    /// Remembers that the user agreed to `period` and puts it in effect.
    public func confirm(_ period: RetentionPeriod) throws {
        let updated = lock.withLock { confirmed.union([period]) }
        try settings?.set(
            updated.map(\.rawValue).sorted().joined(separator: ","), for: Self.confirmedKey)
        lock.withLock { confirmed = updated }
        try save(period)
    }

    /// The days after which maintenance deletes, or `nil` when it must delete nothing.
    var activeDays: Double? { period.days }

    private func save(_ period: RetentionPeriod) throws {
        try settings?.set(period.rawValue, for: Self.periodKey)
        lock.withLock { current = period }
    }

    private func affectedCount(olderThanDays days: Double, now: Date) throws -> Int {
        guard let database else { return 0 }
        return try RankingService(database: database).countExpired(olderThanDays: days, now: now)
    }
}
