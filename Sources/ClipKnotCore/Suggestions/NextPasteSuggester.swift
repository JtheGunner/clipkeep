import Foundation

/// Why an entry is suggested.
public enum SuggestionReason: String, Sendable, Equatable, CaseIterable {
    /// It was pasted right after the entry that was pasted last.
    case sequence
    /// It was pasted into the app that is about to receive the paste.
    case targetApp
    /// It was copied in the session that is still going on.
    case session
    /// It was copied in an earlier session of the same topic.
    case topic

    /// The German label shown in the palette.
    public var label: String {
        switch self {
        case .sequence: "Folge"
        case .targetApp: "Ziel-App"
        case .session: "Sitzung"
        case .topic: "Thema"
        }
    }
}

public struct Suggestion: Sendable, Equatable {
    public let contentID: Int64
    public let score: Double
    /// The signals that contributed, strongest first.
    public let reasons: [SuggestionReason]
}

/// What the suggestions are for: the app that receives the paste and the moment.
public struct SuggestionContext: Sendable, Equatable {
    public var targetBundleID: String?
    public var now: Date

    public init(targetBundleID: String?, now: Date = Date()) {
        self.targetBundleID = targetBundleID
        self.now = now
    }
}

public struct SuggestionConfiguration: Sendable, Equatable {
    public static let `default` = SuggestionConfiguration()

    /// How many entries are suggested at most.
    public var limit = 3
    /// A paste only counts as "the last one" for this long.
    public var lastPasteWindow: TimeInterval = 30 * 60
    /// A paste follows another one when it happens within this time.
    public var sequenceWindow: TimeInterval = 10 * 60
    /// The session counts as going on this long after its last copy.
    public var sessionWindow: TimeInterval = 25 * 60
    /// How many of the latest pastes are looked at.
    public var pasteClipboardLimit = 5_000
    /// How many of the latest copies of a session or topic are looked at.
    public var copyClipboardLimit = 2_000
    /// Half-lives of the evidence, so recent habits count more than old ones.
    public var pasteHalfLife: TimeInterval = 30 * 86_400
    public var sessionHalfLife: TimeInterval = 25 * 60
    public var topicHalfLife: TimeInterval = 30 * 86_400
    public var sequenceWeight = 3.0
    public var targetAppWeight = 2.0
    public var sessionWeight = 2.0
    public var topicWeight = 1.0
    /// An entry needs at least this combined score to be suggested.
    public var minimumScore = 0.5

    public init() {}
}

/// Suggests which clipboard history entries are likely to be pasted next, from local signals only: the
/// entry pasted last and what followed it before, the app that receives the paste, the running
/// session and its topic. Everything is a decayed count over the local clipboard history; no model runs
/// and nothing leaves the machine. Only data before `context.now` is read, so the same code can
/// replay the past for the evaluation.
public struct NextPasteSuggester: Sendable {
    private let database: Database
    private let configuration: SuggestionConfiguration

    public init(database: Database, configuration: SuggestionConfiguration = .default) {
        self.database = database
        self.configuration = configuration
    }

    private struct Paste {
        let contentID: Int64
        let at: Date
        let app: String?
    }

    private struct Dated {
        let contentID: Int64
        let at: Double
    }

    private struct Signals {
        var sequence: [Int64: Double] = [:]
        var targetApp: [Int64: Double] = [:]
        var session: [Int64: Double] = [:]
        var topic: [Int64: Double] = [:]

        var candidateIDs: Set<Int64> {
            Set(sequence.keys).union(targetApp.keys).union(session.keys).union(topic.keys)
        }
    }

    public func suggestions(for context: SuggestionContext) throws -> [Suggestion] {
        guard configuration.limit > 0 else { return [] }
        let now = context.now
        let pastes = try loadPastes(before: now)
        let lastPaste = pastes.last.flatMap {
            now.timeIntervalSince($0.at) <= configuration.lastPasteWindow ? $0 : nil
        }
        var signals = Signals()
        addSequence(to: &signals, pastes: pastes, lastPaste: lastPaste)
        addTargetApp(to: &signals, pastes: pastes, target: context.targetBundleID, now: now)
        try addSessionAndTopic(to: &signals, now: now)

        // What was just pasted is not suggested again.
        let candidates = signals.candidateIDs.subtracting([lastPaste?.contentID].compactMap { $0 })
        guard !candidates.isEmpty else { return [] }
        let usable = try usableIDs(among: candidates, at: now)

        func share(_ values: [Int64: Double], _ id: Int64, _ weight: Double) -> Double {
            guard let value = values[id], let maximum = values.values.max(), maximum > 0 else {
                return 0
            }
            return weight * value / maximum
        }
        let ranked: [Suggestion] = usable.compactMap { id in
            let parts: [(SuggestionReason, Double)] = [
                (.sequence, share(signals.sequence, id, configuration.sequenceWeight)),
                (.targetApp, share(signals.targetApp, id, configuration.targetAppWeight)),
                (.session, share(signals.session, id, configuration.sessionWeight)),
                (.topic, share(signals.topic, id, configuration.topicWeight)),
            ]
            let score = parts.reduce(0) { $0 + $1.1 }
            guard score >= configuration.minimumScore else { return nil }
            return Suggestion(
                contentID: id, score: score,
                reasons: parts.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map(\.0))
        }
        // Equal scores: the entry stored later first, so the order is stable.
        return ranked.sorted { ($0.score, $0.contentID) > ($1.score, $1.contentID) }
            .prefix(configuration.limit).map { $0 }
    }

    // MARK: - Signals

    /// What was pasted right after the entry pasted last, every time it was pasted before.
    private func addSequence(to signals: inout Signals, pastes: [Paste], lastPaste: Paste?) {
        guard let lastPaste, pastes.count > 1 else { return }
        for index in 0..<(pastes.count - 1) where pastes[index].contentID == lastPaste.contentID {
            let next = pastes[index + 1]
            guard next.at.timeIntervalSince(pastes[index].at) <= configuration.sequenceWindow
            else { continue }
            signals.sequence[next.contentID, default: 0] += decay(
                lastPaste.at.timeIntervalSince(next.at), configuration.pasteHalfLife)
        }
    }

    private func addTargetApp(
        to signals: inout Signals, pastes: [Paste], target: String?, now: Date
    ) {
        guard let target else { return }
        for paste in pastes where paste.app == target {
            signals.targetApp[paste.contentID, default: 0] += decay(
                now.timeIntervalSince(paste.at), configuration.pasteHalfLife)
        }
    }

    /// The session of the latest copy counts as going on while that copy is recent; its topic
    /// brings in what was copied in earlier sessions of the same topic.
    private func addSessionAndTopic(to signals: inout Signals, now: Date) throws {
        let current = try database.read { connection in
            try connection.query(
                """
                SELECT e.session_id, e.copied_at, s.topic_id
                FROM copy_events e LEFT JOIN sessions s ON s.id = e.session_id
                WHERE e.copied_at <= ? AND e.session_id IS NOT NULL
                ORDER BY e.copied_at DESC, e.id DESC LIMIT 1
                """, [SQLValue(now)]
            ) { (session: $0.int(0), at: $0.double(1), topic: $0.isNull(2) ? nil : $0.int(2)) }
            .first
        }
        guard let current,
            now.timeIntervalSince1970 - current.at <= configuration.sessionWindow
        else { return }
        let limit = Int64(configuration.copyClipboardLimit)
        let sessionEvents = try database.read { connection in
            try connection.query(
                """
                SELECT content_id, copied_at FROM copy_events
                WHERE session_id = ? AND copied_at <= ? ORDER BY copied_at DESC, id DESC LIMIT ?
                """, [.int(current.session), SQLValue(now), .int(limit)]
            ) { Dated(contentID: $0.int(0), at: $0.double(1)) }
        }
        for event in sessionEvents {
            signals.session[event.contentID, default: 0] += decay(
                now.timeIntervalSince1970 - event.at, configuration.sessionHalfLife)
        }
        guard let topic = current.topic else { return }
        let topicEvents = try database.read { connection in
            try connection.query(
                """
                SELECT e.content_id, e.copied_at FROM copy_events e
                JOIN sessions s ON s.id = e.session_id
                WHERE s.topic_id = ? AND e.session_id != ? AND e.copied_at <= ?
                ORDER BY e.copied_at DESC, e.id DESC LIMIT ?
                """, [.int(topic), .int(current.session), SQLValue(now), .int(limit)]
            ) { Dated(contentID: $0.int(0), at: $0.double(1)) }
        }
        for event in topicEvents {
            signals.topic[event.contentID, default: 0] += decay(
                now.timeIntervalSince1970 - event.at, configuration.topicHalfLife)
        }
    }

    // MARK: - Data

    private func loadPastes(before now: Date) throws -> [Paste] {
        let rows = try database.read { connection in
            try connection.query(
                """
                SELECT content_id, pasted_at, app_bundle_id FROM paste_events
                WHERE pasted_at < ? ORDER BY pasted_at DESC, id DESC LIMIT ?
                """, [SQLValue(now), .int(Int64(configuration.pasteClipboardLimit))]
            ) {
                Paste(
                    contentID: $0.int(0), at: Date(timeIntervalSince1970: $0.double(1)),
                    app: $0.optionalText(2))
            }
        }
        return rows.reversed()
    }

    /// The candidates that can be pasted: stored by then, not deleted, not a parked secret.
    private func usableIDs(among ids: Set<Int64>, at now: Date) throws -> [Int64] {
        let sorted = ids.sorted()
        var usable: [Int64] = []
        // Stay below SQLite's limit on variables.
        for start in stride(from: 0, to: sorted.count, by: 500) {
            let chunk = Array(sorted[start..<min(start + 500, sorted.count)])
            let marks = Array(repeating: "?", count: chunk.count).joined(separator: ",")
            usable += try database.read { connection in
                try connection.query(
                    """
                    SELECT id FROM contents
                    WHERE id IN (\(marks)) AND deleted_at IS NULL AND kind != ?
                        AND first_seen_at <= ?
                    """,
                    chunk.map { SQLValue.int($0) } + [
                        .text(ContentKind.secret.rawValue), SQLValue(now),
                    ]
                ) { $0.int(0) }
            }
        }
        return usable
    }

    private func decay(_ age: TimeInterval, _ halfLife: TimeInterval) -> Double {
        guard halfLife > 0 else { return 1 }
        return pow(0.5, max(age, 0) / halfLife)
    }
}
