import Foundation

/// A calendar day on which at least one session started, with the number of those sessions.
public struct DayChoice: Sendable, Equatable {
    /// Midnight of the day in the calendar the choices were built with.
    public let day: Date
    public let sessionCount: Int

    public init(day: Date, sessionCount: Int) {
        self.day = day
        self.sessionCount = sessionCount
    }
}

public struct EntryOccurrence: Sendable, Equatable {
    public let copiedAt: Date
    public let appName: String?
    public let windowTitle: String?
    public let url: String?
    public let sessionID: Int64?
}

/// Everything the detail pane shows about one stored text.
public struct EntryDetail: Sendable, Equatable {
    public let contentID: Int64
    public let text: String
    public let kind: String
    public let isPinned: Bool
    public let isStarred: Bool
    public let occurrenceCount: Int
    /// Newest first, at most `ClipboardBrowser.occurrenceLimit`.
    public let occurrences: [EntryOccurrence]
    public let entities: [SessionSummary.EntityShare]
    public let score: ScoreExplanation?
    /// The text recognised in an image entry, or nil when there is none (yet).
    public let imageText: String?
    /// True when the text in an image was recognised but kept out because it held a secret.
    public let imageTextWithheld: Bool
    /// The pasteboard types of the rich flavours stored with a text, sorted; empty for none.
    public let flavourTypes: [String]

    /// The colour swatch or image the detail shows large above the text.
    public var preview: EntryPreview { EntryPreview(kind: kind, text: text) }
}

/// Read side of the clipboard history window: the days and topics the filters offer, and the
/// detail of one entry.
public struct ClipboardBrowser: Sendable {
    public static let occurrenceLimit = 20
    private static let topicScanLimit = 100_000

    private let database: Database
    private let reads: ReadConnection
    private let sessions: SessionService
    private let topics: TopicService
    private let ranking: RankingService

    /// A cheap fingerprint of what the clipboard history shows. It changes when a copy is recorded, an entry
    /// is deleted or restored, or a parked secret is restored, so an open window can tell it is out of date
    /// without loading the lists. It reads index-backed counts only, never entry text.
    public func changeToken() throws -> String {
        try database.read(from: reads) { connection in
            try connection.query(
                """
                SELECT
                    (SELECT count(*) FROM contents),
                    (SELECT count(*) FROM contents WHERE deleted_at IS NOT NULL),
                    (SELECT coalesce(max(id), 0) FROM contents),
                    (SELECT count(*) FROM copy_events),
                    (SELECT coalesce(max(id), 0) FROM copy_events),
                    (SELECT count(*) FROM parked_secrets),
                    (SELECT coalesce(sum(id), 0) FROM parked_secrets),
                    (SELECT count(*) FROM parked_secrets WHERE state = 'parked')
                """
            ) { row in (0..<8).map { String(row.int(Int32($0))) }.joined(separator: ":") }
            .first ?? ""
        }
    }

    /// `reads` is where the lookups behind the list and its filters run: the change token, the
    /// days, topics and entities. The detail of an entry, with its session and topic, and
    /// `sessions` always read on the writer.
    public init(
        database: Database, ranking: RankingConfiguration = .default,
        sessions: SessionConfiguration = .default, reads: ReadConnection = .writer
    ) {
        self.database = database
        self.reads = reads
        self.sessions = SessionService(database: database, configuration: sessions)
        self.topics = TopicService(database: database, reads: reads)
        self.ranking = RankingService(
            database: database, configuration: ranking, sessions: sessions)
    }

    // MARK: - Sessions

    /// Newest first. Pass the last session of the previous page as `after`. With `entity`, only
    /// sessions in which an item with that entity was copied.
    public func sessions(
        limit: Int = 50, after: SessionSummary? = nil, entity: EntityFilter? = nil
    ) throws -> [SessionSummary] {
        guard let entity else { return try sessions.sessions(limit: limit, after: after) }
        guard limit > 0 else { return [] }
        let cursor = after.map { ($0.startedAt.timeIntervalSince1970, $0.id) } ?? (.infinity, .max)
        return try database.read { connection in
            try connection.query(
                """
                SELECT \(SessionService.summaryColumns) FROM sessions
                WHERE event_count > 0 AND (started_at, id) < (?, ?) AND id IN (
                    SELECT e.session_id FROM entities n
                    JOIN contents k ON k.id = n.content_id AND k.deleted_at IS NULL
                    JOIN copy_events e ON e.content_id = n.content_id
                    WHERE n.kind = ? AND n.value = ? AND e.session_id IS NOT NULL)
                ORDER BY started_at DESC, id DESC LIMIT ?
                """,
                [
                    .double(cursor.0), .int(cursor.1), .text(entity.kind), .text(entity.value),
                    .int(Int64(limit)),
                ], map: SessionService.summary)
        }
    }

    /// Width of the time buckets `days` groups copies by in the database. Every time zone offset
    /// is a multiple of 15 minutes, so a bucket never straddles a midnight.
    private static let dayBucketSeconds = 900.0

    /// Every day with a copy of a kept (not deleted) item, newest first, with the number of
    /// distinct sessions that have a copy on that day. This is the rule the list uses for
    /// `SearchFilter.copiedOn` (the day of `copy_events.copied_at`, deleted items left out), so
    /// every day offered here lists at least one entry and no day with entries is missing; a
    /// session that runs past midnight counts on both days. With `entity`, only copies of items
    /// with that entity.
    ///
    /// The database reduces the copies to the distinct (15-minute bucket, session) pairs; the
    /// days are cut in Swift at the midnights of `calendar`, whatever its time zone is.
    public func days(entity: EntityFilter? = nil, calendar: Calendar = .current) throws
        -> [DayChoice]
    {
        var sql = """
            SELECT CAST(e.copied_at / \(Self.dayBucketSeconds) AS INTEGER) AS bucket, e.session_id
            FROM copy_events e JOIN contents c ON c.id = e.content_id AND c.deleted_at IS NULL
            """
        var parameters: [SQLValue] = []
        if let entity {
            sql += """

                WHERE e.content_id IN (
                    SELECT n.content_id FROM entities n WHERE n.kind = ? AND n.value = ?)
                """
            parameters = [.text(entity.kind), .text(entity.value)]
        }
        sql += "\nGROUP BY bucket, e.session_id"
        let pairs: [(bucket: Int64, session: Int64?)] = try database.read(from: reads) {
            connection in
            try connection.query(sql, parameters) {
                (bucket: $0.int(0), session: $0.isNull(1) ? nil : $0.int(1))
            }
        }
        var sessionsByDay: [Date: Set<Int64>] = [:]
        for pair in pairs {
            let moment = Date(timeIntervalSince1970: Double(pair.bucket) * Self.dayBucketSeconds)
            let day = calendar.startOfDay(for: moment)
            sessionsByDay[day, default: []].formUnion(pair.session.map { [$0] } ?? [])
        }
        return sessionsByDay.map { DayChoice(day: $0.key, sessionCount: $0.value.count) }
            .sorted { $0.day > $1.day }
    }

    /// Topics that have a session with the entity (all topics without a filter).
    public func topics(limit: Int = 100, entity: EntityFilter? = nil) throws -> [TopicSummary] {
        let all = try topics.topics(limit: entity == nil ? limit : Self.topicScanLimit)
        guard let entity else { return all }
        let ids: Set<Int64> = try database.read(from: reads) { connection in
            Set(
                try connection.query(
                    """
                    SELECT DISTINCT s.topic_id FROM entities n
                    JOIN contents k ON k.id = n.content_id AND k.deleted_at IS NULL
                    JOIN copy_events e ON e.content_id = n.content_id
                    JOIN sessions s ON s.id = e.session_id
                    WHERE n.kind = ? AND n.value = ? AND s.topic_id IS NOT NULL
                    """,
                    [.text(entity.kind), .text(entity.value)]
                ) { $0.int(0) })
        }
        return Array(all.filter { ids.contains($0.id) }.prefix(max(limit, 0)))
    }

    /// One session by id, nil when it does not exist.
    public func session(withID id: Int64) throws -> SessionSummary? {
        try sessions.sessions(ids: [id]).first
    }

    /// The topic a session belongs to and why, nil for a session without one.
    public func topicInfo(ofSession sessionID: Int64) throws -> SessionTopicInfo? {
        try database.read { connection in
            try connection.query(
                """
                SELECT t.id, t.label, t.keywords, s.topic_reason, s.topic_locked
                FROM sessions s JOIN topics t ON t.id = s.topic_id WHERE s.id = ?
                """,
                [.int(sessionID)]
            ) { row in
                SessionTopicInfo(
                    topicID: row.int(0), label: row.text(1),
                    keywords: SessionService.decode(row.text(2)), reason: row.text(3),
                    isLocked: row.int(4) != 0)
            }.first
        }
    }

    /// The most common entities, for the filter menu. Placeholders of parked secrets and deleted
    /// items do not count.
    public func entityChoices(limit: Int = 30) throws -> [EntityChoice] {
        guard limit > 0 else { return [] }
        return try database.read(from: reads) { connection in
            try connection.query(
                """
                SELECT n.kind, n.value, count(*) AS uses FROM entities n
                JOIN contents c ON c.id = n.content_id
                WHERE c.deleted_at IS NULL AND c.kind != 'secret'
                GROUP BY n.kind, n.value ORDER BY uses DESC, n.value LIMIT ?
                """,
                [.int(Int64(limit))]
            ) {
                EntityChoice(
                    filter: EntityFilter(kind: $0.text(0), value: $0.text(1)), uses: Int($0.int(2)))
            }
        }
    }

    /// The entity each of these contents shows in its list row; a content without one is left out.
    public func entities(contentIDs: [Int64]) throws -> [Int64: RowEntity] {
        guard !contentIDs.isEmpty else { return [:] }
        let marks = Array(repeating: "?", count: contentIDs.count).joined(separator: ",")
        let found = try database.read(from: reads) { connection in
            try connection.query(
                "SELECT content_id, kind, value FROM entities WHERE content_id IN (\(marks))",
                contentIDs.map { SQLValue.int($0) }
            ) { (id: $0.int(0), entity: EntityFilter(kind: $0.text(1), value: $0.text(2))) }
        }
        return Dictionary(grouping: found, by: \.id).compactMapValues { group in
            RowEntity(entities: group.map(\.entity))
        }
    }

    // MARK: - Detail

    public func detail(contentID: Int64, now: Date = Date()) throws -> EntryDetail? {
        guard let stored = try database.read({ try Self.load(contentID, in: $0) }) else {
            return nil
        }
        return EntryDetail(
            contentID: contentID, text: stored.text, kind: stored.kind, isPinned: stored.isPinned,
            isStarred: stored.isStarred, occurrenceCount: stored.occurrenceCount,
            occurrences: stored.occurrences, entities: stored.entities,
            score: try ranking.explain(contentID: contentID, now: now),
            imageText: stored.imageText, imageTextWithheld: stored.imageTextWithheld,
            flavourTypes: stored.flavourTypes)
    }

    private struct StoredDetail {
        let text: String
        let kind: String
        let isPinned: Bool
        let isStarred: Bool
        let occurrenceCount: Int
        let occurrences: [EntryOccurrence]
        let entities: [SessionSummary.EntityShare]
        let imageText: String?
        let imageTextWithheld: Bool
        let flavourTypes: [String]
    }

    private static func load(_ contentID: Int64, in connection: Connection) throws -> StoredDetail?
    {
        let rows = try connection.query(
            """
            SELECT text, kind, pinned, starred,
                CASE WHEN kind = 'image' AND image_text_state = 1 AND image_text <> ''
                    THEN image_text END,
                kind = 'image' AND image_text_state = 2
            FROM contents WHERE id = ? AND deleted_at IS NULL
            """,
            [.int(contentID)]
        ) {
            (
                $0.text(0), $0.text(1), $0.int(2) != 0, $0.int(3) != 0, $0.optionalText(4),
                $0.int(5) != 0
            )
        }
        guard let content = rows.first else { return nil }
        let count =
            try connection.query(
                "SELECT count(*) FROM copy_events WHERE content_id = ?", [.int(contentID)]
            ) { Int($0.int(0)) }.first ?? 0
        let occurrences = try connection.query(
            """
            SELECT copied_at, app_name, window_title, url, session_id FROM copy_events
            WHERE content_id = ? ORDER BY copied_at DESC, id DESC LIMIT ?
            """,
            [.int(contentID), .int(Int64(occurrenceLimit))]
        ) { row in
            EntryOccurrence(
                copiedAt: Date(timeIntervalSince1970: row.double(0)),
                appName: row.optionalText(1), windowTitle: row.optionalText(2),
                url: row.optionalText(3), sessionID: row.isNull(4) ? nil : row.int(4))
        }
        let entities = try connection.query(
            "SELECT kind, value FROM entities WHERE content_id = ? ORDER BY kind, value",
            [.int(contentID)]
        ) { SessionSummary.EntityShare(kind: $0.text(0), value: $0.text(1), count: 1) }
        return StoredDetail(
            text: content.0, kind: content.1, isPinned: content.2, isStarred: content.3,
            occurrenceCount: count, occurrences: occurrences, entities: entities,
            imageText: content.4, imageTextWithheld: content.5,
            flavourTypes: try FlavourStore.types(contentID: contentID, in: connection))
    }
}

/// A specific entity, such as a repository or a domain.
public struct EntityFilter: Sendable, Equatable, Hashable {
    public let kind: String
    public let value: String

    public init(kind: String, value: String) {
        self.kind = kind
        self.value = value
    }
}

public struct EntityChoice: Sendable, Equatable {
    public let filter: EntityFilter
    public let uses: Int
}

public struct SessionTopicInfo: Sendable, Equatable {
    public let topicID: Int64
    public let label: String
    public let keywords: [String]
    public let reason: String
    /// True when the user placed the session by hand.
    public let isLocked: Bool
}
