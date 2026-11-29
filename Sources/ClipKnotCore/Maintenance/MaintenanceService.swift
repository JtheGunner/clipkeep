import Foundation

/// What one maintenance pass did. A step that failed is listed in `failures` by name; the
/// error is not kept because it could mention stored content.
public struct MaintenanceReport: Sendable, Equatable {
    public var sessionsRebuilt = false
    public var topicsPlaced = 0
    public var tierChanges = 0
    public var purged = 0
    public var retained = 0
    public var expired = 0
    public var indexed = 0
    public var failures: [String] = []
}

/// The periodic upkeep: sessions that are missing, topics for settled sessions, importance and
/// tiers that follow the clock, deleted items past their undo window and fingerprints of
/// older contents. Every step is independent: one that fails does not stop the others, and a
/// pass can be repeated at any time.
public struct MaintenanceService: Sendable {
    /// How long a deleted item can be restored.
    public static let undoWindowDays = 30.0
    private static let indexBatches = 50

    private let database: Database
    private let ranking: RankingConfiguration
    private let clipboardRetention: ClipboardRetention?

    /// `clipboardRetention` is the user's "Aufbewahrung" choice; without it nothing ages out.
    public init(
        database: Database, ranking: RankingConfiguration = .default,
        clipboardRetention: ClipboardRetention? = nil
    ) {
        self.database = database
        self.ranking = ranking
        self.clipboardRetention = clipboardRetention
    }

    public func run(now: Date = Date()) -> MaintenanceReport {
        var report = MaintenanceReport()
        let sessions = SessionService(database: database)
        let rankingService = RankingService(database: database, configuration: ranking)
        // Purge and retention re-cut the sessions when they delete something, so they run
        // before the steps that read sessions.
        step("purge", &report) {
            $0.purged = try ItemActions(database: database, configuration: ranking)
                .purgeDeleted(olderThanDays: Self.undoWindowDays, now: now)
        }
        step("retention", &report) {
            $0.retained = try rankingService.applyRetention(now: now)
        }
        step("expiry", &report) {
            guard let days = clipboardRetention?.activeDays else { return }
            $0.expired = try rankingService.deleteExpired(olderThanDays: days, now: now)
        }
        step("sessions", &report) {
            $0.sessionsRebuilt = try sessions.rebuildIfNeeded()
        }
        step("ranking", &report) {
            $0.tierChanges = try rankingService.refreshAll(now: now)
        }
        step("topics", &report) {
            $0.topicsPlaced = try TopicService(database: database).cluster(now: now)
        }
        step("index", &report) {
            let store = ContentStore(database: database, ranking: ranking)
            for _ in 0..<Self.indexBatches {
                let done = try store.indexUnfingerprintedContents()
                if done == 0 { break }
                $0.indexed += done
            }
        }
        return report
    }

    private func step(
        _ name: String, _ report: inout MaintenanceReport,
        _ work: (inout MaintenanceReport) throws -> Void
    ) {
        do {
            try work(&report)
        } catch {
            report.failures.append(name)
        }
    }
}
