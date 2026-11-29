import Foundation

// MARK: - Inputs

/// One event of the suggestion corpus. A copy stores `text` as a clipboard history entry (`app` is the app
/// it came from); a paste logs that the entry with this text was pasted into `app`.
public struct PasteEvalEvent: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case copy
        case paste
    }

    public let kind: Kind
    public let text: String
    /// Minutes since the start of the corpus.
    public let minute: Double
    public let app: String?
}

public struct PasteEvalCorpus: Codable, Sendable, Equatable {
    public let events: [PasteEvalEvent]

    public init(events: [PasteEvalEvent]) {
        self.events = events
    }
}

// MARK: - Results

/// How well the suggestions predicted the pastes. A paste is a hit when the pasted entry is among
/// the suggestions that were shown before it happened. The numbers hold no text, so a report on
/// real data is safe to share.
public struct SuggestionMetrics: Codable, Sendable, Equatable {
    /// Pastes that were judged.
    public var pasteCount: Int
    /// Share of pastes that had at least one suggestion.
    public var coverage: Double
    public var hitAt1: Double
    /// Share of pastes whose entry was among the suggestions (at most `limit` of them).
    public var hitAtLimit: Double
    public var limit: Int
    /// Mean of 1/rank within the suggestions, 0 when the entry was not suggested.
    public var meanReciprocalRank: Double
    /// Of all suggestions shown, the share that was the entry pasted next.
    public var precision: Double
    /// The same hit rate for a palette that only lists the most recent copies.
    public var recentCopiesHitAtLimit: Double
}

public struct SuggestionRegression: Sendable, Equatable {
    public let metric: String
    public let baseline: Double
    public let actual: Double
}

/// Stored reference values; a quality metric may fall by at most `tolerance` (absolute).
public struct SuggestionBaseline: Codable, Sendable, Equatable {
    public var metrics: SuggestionMetrics
    public var tolerance: Double

    public init(metrics: SuggestionMetrics, tolerance: Double = 0.02) {
        self.metrics = metrics
        self.tolerance = tolerance
    }

    public func regressions(of actual: SuggestionMetrics) -> [SuggestionRegression] {
        var found: [SuggestionRegression] = []
        func check(_ name: String, _ base: Double, _ now: Double) {
            if now < base - tolerance {
                found.append(SuggestionRegression(metric: name, baseline: base, actual: now))
            }
        }
        if actual.pasteCount < metrics.pasteCount {
            found.append(
                SuggestionRegression(
                    metric: "pastes", baseline: Double(metrics.pasteCount),
                    actual: Double(actual.pasteCount)))
        }
        check("coverage", metrics.coverage, actual.coverage)
        check("hit@1", metrics.hitAt1, actual.hitAt1)
        check("hit@\(metrics.limit)", metrics.hitAtLimit, actual.hitAtLimit)
        check("MRR", metrics.meanReciprocalRank, actual.meanReciprocalRank)
        check("precision", metrics.precision, actual.precision)
        return found
    }
}

public enum SuggestionEvalError: Error, Equatable {
    /// No paste could be judged, so there is nothing to measure.
    case noPastes
}

// MARK: - Running

/// Replays the past: for every logged paste it asks for suggestions as of the moment just before
/// it, using only what was known then, and checks whether the pasted entry was among them.
/// `run(corpus:)` builds a throwaway database from fictional events; `run(database:)` judges a
/// real clipboard history in place and only reads from it.
public enum SuggestionEvaluator {
    public static func run(
        corpus: PasteEvalCorpus, configuration: SuggestionConfiguration = .default
    ) throws -> SuggestionMetrics {
        try withDatabase { database in
            let store = ContentStore(database: database)
            let origin = Date(timeIntervalSince1970: 1_700_000_000)
            for event in corpus.events.sorted(by: { $0.minute < $1.minute }) {
                let date = origin.addingTimeInterval(event.minute * 60)
                switch event.kind {
                case .copy:
                    _ = try store.record(
                        text: event.text, copiedAt: date,
                        context: CopyContext(appBundleID: event.app, appName: event.app))
                case .paste:
                    try recordPaste(of: event.text, into: event.app, at: date, in: database)
                }
            }
            try TopicService(database: database).cluster(
                now: origin.addingTimeInterval(
                    (corpus.events.map(\.minute).max() ?? 0) * 60 + 86_400))
            return try run(database: database, configuration: configuration)
        }
    }

    public static func run(
        database: Database, configuration: SuggestionConfiguration = .default
    ) throws -> SuggestionMetrics {
        let pastes = try database.read { connection in
            try connection.query(
                """
                SELECT p.content_id, p.pasted_at, p.app_bundle_id FROM paste_events p
                JOIN contents c ON c.id = p.content_id
                WHERE c.deleted_at IS NULL AND c.kind != ?
                ORDER BY p.pasted_at, p.id
                """, [.text(ContentKind.secret.rawValue)]
            ) {
                (
                    contentID: $0.int(0), at: Date(timeIntervalSince1970: $0.double(1)),
                    app: $0.optionalText(2)
                )
            }
        }
        guard !pastes.isEmpty else { throw SuggestionEvalError.noPastes }

        let suggester = NextPasteSuggester(database: database, configuration: configuration)
        var covered = 0
        var hitsAt1 = 0
        var hitsAtLimit = 0
        var reciprocal = 0.0
        var shown = 0
        var recentHits = 0
        for paste in pastes {
            let suggested = try suggester.suggestions(
                for: SuggestionContext(targetBundleID: paste.app, now: paste.at)
            ).map(\.contentID)
            shown += suggested.count
            if !suggested.isEmpty { covered += 1 }
            if let index = suggested.firstIndex(of: paste.contentID) {
                hitsAtLimit += 1
                if index == 0 { hitsAt1 += 1 }
                reciprocal += 1 / Double(index + 1)
            }
            let recent = try recentCopies(
                before: paste.at, limit: configuration.limit, in: database)
            if recent.contains(paste.contentID) { recentHits += 1 }
        }
        let count = Double(pastes.count)
        return SuggestionMetrics(
            pasteCount: pastes.count, coverage: Double(covered) / count,
            hitAt1: Double(hitsAt1) / count, hitAtLimit: Double(hitsAtLimit) / count,
            limit: configuration.limit, meanReciprocalRank: reciprocal / count,
            precision: shown == 0 ? 0 : Double(hitsAtLimit) / Double(shown),
            recentCopiesHitAtLimit: Double(recentHits) / count)
    }

    /// The entries copied last, newest first: what a palette without suggestions lists on top.
    private static func recentCopies(before date: Date, limit: Int, in database: Database) throws
        -> [Int64]
    {
        try database.read { connection in
            try connection.query(
                """
                SELECT e.content_id FROM copy_events e JOIN contents c ON c.id = e.content_id
                WHERE e.copied_at <= ? AND c.deleted_at IS NULL AND c.kind != ?
                GROUP BY e.content_id ORDER BY max(e.copied_at) DESC LIMIT ?
                """,
                [SQLValue(date), .text(ContentKind.secret.rawValue), .int(Int64(max(limit, 0)))]
            ) { $0.int(0) }
        }
    }

    private static func recordPaste(
        of text: String, into app: String?, at date: Date, in database: Database
    ) throws {
        try database.write { connection in
            let ids = try connection.query(
                "SELECT id FROM contents WHERE hash = ?",
                [.text(ContentHashing.canonicalHash(text))]
            ) { $0.int(0) }
            // A paste of something never copied cannot happen in the app; ignore it.
            guard let id = ids.first else { return }
            try connection.execute(
                "INSERT INTO paste_events (content_id, pasted_at, app_bundle_id) VALUES (?, ?, ?)",
                [.int(id), SQLValue(date), SQLValue(app)])
        }
    }

    private static func withDatabase<T>(_ body: (Database) throws -> T) throws -> T {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipknot-eval-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        let database = try Database(
            path: directory.appendingPathComponent("eval.db").path, key: key)
        try Schema.migrator.migrate(database)
        return try body(database)
    }
}

// MARK: - Report

extension SuggestionMetrics {
    /// A Markdown table of all metrics; it contains numbers only.
    public func report(title: String, regressions: [SuggestionRegression] = []) -> String {
        func percent(_ value: Double) -> String { String(format: "%.1f %%", value * 100) }
        var lines = [
            "# \(title)", "", "| Metric | Value |", "|---|---|",
            "| Pastes judged | \(pasteCount) |",
            "| Coverage (a suggestion was shown) | \(percent(coverage)) |",
            "| Hit@1 | \(percent(hitAt1)) |",
            "| Hit@\(limit) | \(percent(hitAtLimit)) |",
            "| MRR | \(String(format: "%.3f", meanReciprocalRank)) |",
            "| Precision of the suggestions shown | \(percent(precision)) |",
            "| Reference: last \(limit) copies, hit@\(limit) | \(percent(recentCopiesHitAtLimit)) |",
        ]
        if regressions.isEmpty {
            lines += ["", "No regression against the baseline."]
        } else {
            lines += ["", "**Regressions:**"]
            lines += regressions.map {
                "- \($0.metric): \(String(format: "%.3f", $0.actual)) (baseline \(String(format: "%.3f", $0.baseline)))"
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
