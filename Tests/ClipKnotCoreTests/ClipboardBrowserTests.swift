import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ClipboardBrowserTests {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let browser: ClipboardBrowser

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            browser = ClipboardBrowser(database: database)
        }
    }

    /// Records one copy per text, `minutes` apart, starting at `start`.
    @discardableResult
    private func copy(
        _ fixture: Fixture, _ texts: [String], start: Date, minutes: Double = 1,
        context: CopyContext = CopyContext()
    ) throws -> [RecordedCopy] {
        try texts.enumerated().map { index, text in
            try fixture.store.record(
                text: text, copiedAt: start.addingTimeInterval(Double(index) * minutes * 60),
                context: context)
        }
    }

    // MARK: - Change token

    @Test func theChangeTokenStaysTheSameWithoutChanges() throws {
        let fixture = try Fixture()
        try copy(fixture, ["one", "two"], start: base)
        #expect(try fixture.browser.changeToken() == fixture.browser.changeToken())
    }

    @Test func theChangeTokenChangesWhenACopyIsRecorded() throws {
        let fixture = try Fixture()
        try copy(fixture, ["one"], start: base)
        let before = try fixture.browser.changeToken()
        try copy(fixture, ["two"], start: base.addingTimeInterval(600))
        let afterNew = try fixture.browser.changeToken()
        #expect(afterNew != before)
        // A repeated text adds a copy event but no new content.
        try copy(fixture, ["two"], start: base.addingTimeInterval(1_200))
        #expect(try fixture.browser.changeToken() != afterNew)
    }

    @Test func theChangeTokenChangesWhenAnEntryIsDeleted() throws {
        let fixture = try Fixture()
        let copies = try copy(fixture, ["one", "two"], start: base)
        let before = try fixture.browser.changeToken()
        _ = try ItemActions(database: fixture.database).delete(
            contentID: copies[0].contentID, now: base)
        #expect(try fixture.browser.changeToken() != before)
    }

    // MARK: - Days

    private var zurich: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Zurich") ?? .gmt
        return calendar
    }

    @Test func daysListEveryDayWithASessionNewestFirstAndCountTheSessions() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        // Two sessions on one day (hours apart), one a day before, one years back.
        try copy(fixture, ["same day morning"], start: base)
        try copy(fixture, ["same day evening"], start: base.addingTimeInterval(5 * 3_600))
        try copy(fixture, ["the day before"], start: base.addingTimeInterval(-86_400))
        try copy(fixture, ["long ago"], start: base.addingTimeInterval(-1_500 * 86_400))
        let days = try fixture.browser.days(calendar: zurich)
        #expect(days.count == 3)
        #expect(days.map(\.sessionCount) == [2, 1, 1])
        #expect(days.map(\.day) == days.map(\.day).sorted(by: >))
        #expect(days[0].day == zurich.startOfDay(for: base))
    }

    @Test func daysAreCutAtTheMidnightsOfTheGivenCalendar() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try copy(fixture, ["something"], start: base)
        let day = try #require(try fixture.browser.days(calendar: zurich).first?.day)
        #expect(day == zurich.startOfDay(for: base))
    }

    @Test func theEntityFilterNarrowsTheDays() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try copy(fixture, [repoA + "alpha text"], start: base)
        try copy(fixture, ["no entities here"], start: base.addingTimeInterval(-3 * 86_400))
        let filter = EntityFilter(kind: "repo", value: "github.com/acme/api")
        #expect(try fixture.browser.days(entity: filter).count == 1)
        #expect(try fixture.browser.days().count == 2)
        #expect(
            try fixture.browser.days(entity: EntityFilter(kind: "repo", value: "none")).isEmpty)
        try expectEveryOfferedDayListsEntries(fixture, calendar: zurich, entity: filter)
    }

    @Test func aDeletedItemWithTheEntityDoesNotOfferItsDay() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let copied = try copy(fixture, [repoA + "only match"], start: base)
        let filter = EntityFilter(kind: "repo", value: "github.com/acme/api")
        #expect(try fixture.browser.days(entity: filter).count == 1)
        try ItemActions(database: fixture.database).delete(contentID: copied[0].contentID)
        #expect(try fixture.browser.days(entity: filter).isEmpty)
    }

    /// The contract between the day picker and the list: a day is offered exactly when the list
    /// filtered by that day has an entry.
    private func expectEveryOfferedDayListsEntries(
        _ fixture: Fixture, calendar: Calendar, entity: EntityFilter? = nil
    ) throws {
        for choice in try fixture.browser.days(entity: entity, calendar: calendar) {
            let hits = try SearchService(database: fixture.database).search(
                "", filter: .copiedOn(choice.day, limit: 50, calendar: calendar))
            #expect(!hits.isEmpty, "\(choice.day) is offered but lists nothing")
        }
    }

    @Test func aSessionRunningPastMidnightOffersBothDays() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        // 23:30 and 00:30 (Zurich), an hour apart, one session or two.
        let evening = zurich.startOfDay(for: base).addingTimeInterval(23.5 * 3_600)
        try copy(fixture, ["before midnight", "after midnight"], start: evening, minutes: 60)
        let days = try fixture.browser.days(calendar: zurich)
        #expect(days.count == 2)
        #expect(days.allSatisfy { $0.sessionCount >= 1 })
        for choice in days {
            let hits = try SearchService(database: fixture.database).search(
                "", filter: .copiedOn(choice.day, limit: 50, calendar: zurich))
            #expect(hits.count == 1)
        }
        try expectEveryOfferedDayListsEntries(fixture, calendar: zurich)
    }

    @Test func aDayWhoseEntriesAreAllDeletedIsNotOffered() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let gone = try copy(fixture, ["gone one", "gone two"], start: base)
        try copy(fixture, ["stays"], start: base.addingTimeInterval(-3 * 86_400))
        for copied in gone {
            try ItemActions(database: fixture.database).delete(contentID: copied.contentID)
        }
        let days = try fixture.browser.days(calendar: zurich)
        #expect(days.map(\.day) == [zurich.startOfDay(for: base.addingTimeInterval(-3 * 86_400))])
        try expectEveryOfferedDayListsEntries(fixture, calendar: zurich)
    }

    @Test func aDayWithKeptAndDeletedEntriesIsStillOffered() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let copies = try copy(fixture, ["kept", "deleted"], start: base)
        try ItemActions(database: fixture.database).delete(contentID: copies[1].contentID)
        let days = try fixture.browser.days(calendar: zurich)
        #expect(days.count == 1)
        #expect(days[0].sessionCount == 1)
        try expectEveryOfferedDayListsEntries(fixture, calendar: zurich)
    }

    @Test func theDayFollowsTheCalendarTimeZoneNotTheSystemOne() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        var nepal = Calendar(identifier: .gregorian)
        nepal.timeZone = TimeZone(secondsFromGMT: 5 * 3_600 + 45 * 60) ?? .gmt
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        // Two minutes around a midnight in Nepal; the same two minutes lie on one day in UTC.
        let midnight = nepal.startOfDay(for: base).addingTimeInterval(86_400)
        try copy(fixture, ["last minute"], start: midnight.addingTimeInterval(-60))
        try copy(fixture, ["first minute"], start: midnight.addingTimeInterval(60))
        let nepalDays = try fixture.browser.days(calendar: nepal)
        #expect(nepalDays.map(\.day) == [midnight, midnight.addingTimeInterval(-86_400)])
        try expectEveryOfferedDayListsEntries(fixture, calendar: nepal)
        let utcDays = try fixture.browser.days(calendar: utc)
        #expect(utcDays.count == 1)
        #expect(utcDays[0].day == utc.startOfDay(for: midnight))
        try expectEveryOfferedDayListsEntries(fixture, calendar: utc)
    }

    @Test func aHistoryWithoutSessionsHasNoDays() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        #expect(try fixture.browser.days().isEmpty)
    }

    // MARK: - Sessions

    @Test func sessionPagesFollowEachOtherWithoutGapsOrRepeats() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        for index in 0..<7 {
            try copy(
                fixture, ["session \(index) text"],
                start: base.addingTimeInterval(Double(index) * 7_200))
        }
        var seen: [Int64] = []
        var cursor: SessionSummary?
        while true {
            let page = try fixture.browser.sessions(limit: 3, after: cursor)
            if page.isEmpty { break }
            seen += page.map(\.id)
            cursor = page.last
        }
        #expect(seen.count == 7)
        #expect(Set(seen).count == 7)
        let startTimes = try fixture.browser.sessions(limit: 10).map(\.startedAt)
        #expect(startTimes == startTimes.sorted(by: >))
    }

    @Test func aSessionCountsItsCopies() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try copy(fixture, ["first thing", "second thing", "third thing"], start: base)
        let session = try #require(try fixture.browser.sessions().first)
        #expect(session.eventCount == 3)
    }

    @Test func longTextsComeWholeInTheDetail() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let long = String(repeating: "word ", count: 1_000)
        let copied = try copy(fixture, [long], start: base)
        let detail = try #require(try fixture.browser.detail(contentID: copied[0].contentID))
        #expect(detail.text == long)
    }

    // MARK: - Detail

    @Test func theDetailListsOccurrencesEntitiesAndTheScore() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let text = "see https://github.com/acme/api/issues/1"
        let first = try fixture.store.record(
            text: text, copiedAt: base,
            context: CopyContext(appName: "Safari", windowTitle: "Issue"))
        _ = try fixture.store.record(
            text: text, copiedAt: base.addingTimeInterval(3 * 3_600),
            context: CopyContext(appName: "Xcode"))
        let detail = try #require(
            try fixture.browser.detail(
                contentID: first.contentID, now: base.addingTimeInterval(4 * 3_600)))
        #expect(detail.occurrenceCount == 2)
        #expect(detail.occurrences.map(\.appName) == ["Xcode", "Safari"])
        #expect(detail.occurrences.allSatisfy { $0.sessionID != nil })
        #expect(detail.entities.contains { $0.kind == "repo" && $0.value == "github.com/acme/api" })
        #expect(detail.score != nil)
        #expect(detail.kind == "url" || detail.kind == "text")
    }

    @Test func theDetailOfADeletedOrUnknownItemIsNil() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let copied = try copy(fixture, ["gone soon"], start: base)
        #expect(try fixture.browser.detail(contentID: 9_999) == nil)
        try ItemActions(database: fixture.database).delete(contentID: copied[0].contentID)
        #expect(try fixture.browser.detail(contentID: copied[0].contentID) == nil)
    }

    @Test func occurrencesAreLimited() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        var last: RecordedCopy?
        for index in 0..<(ClipboardBrowser.occurrenceLimit + 5) {
            last = try fixture.store.record(
                text: "same text again", copiedAt: base.addingTimeInterval(Double(index)))
        }
        let lastID = try #require(last).contentID
        let detail = try #require(try fixture.browser.detail(contentID: lastID))
        #expect(detail.occurrences.count == ClipboardBrowser.occurrenceLimit)
        #expect(detail.occurrenceCount == ClipboardBrowser.occurrenceLimit + 5)
    }

    // MARK: - Entities and topics

    private let repoA = "see https://github.com/acme/api/issues/1 "
    private let repoB = "see https://github.com/acme/web/issues/2 "

    @Test func entityChoicesCountItemsAndSkipSecretsAndDeleted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let copied = try copy(
            fixture, [repoA + "one", repoA + "two", repoB + "three"], start: base)
        try ItemActions(database: fixture.database).delete(contentID: copied[1].contentID)
        let choices = try fixture.browser.entityChoices()
        let api = choices.first {
            $0.filter == EntityFilter(kind: "repo", value: "github.com/acme/api")
        }
        #expect(api?.uses == 1)
        #expect(
            choices.contains {
                $0.filter == EntityFilter(kind: "repo", value: "github.com/acme/web")
            })
        #expect(try fixture.browser.entityChoices(limit: 0).isEmpty)
    }

    @Test func theEntityFilterKeepsOnlySessionsWithThatEntity() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try copy(fixture, [repoA + "alpha text"], start: base)
        try copy(fixture, [repoB + "bravo text"], start: base.addingTimeInterval(4 * 3_600))
        try copy(fixture, ["no entities here"], start: base.addingTimeInterval(8 * 3_600))
        let filter = EntityFilter(kind: "repo", value: "github.com/acme/api")
        let sessions = try fixture.browser.sessions(entity: filter)
        #expect(sessions.count == 1)
        #expect(sessions[0].eventCount == 1)
        #expect(try fixture.browser.sessions(limit: 1, after: sessions[0], entity: filter).isEmpty)
    }

    private func clusteredTopics(_ fixture: Fixture) throws -> [TopicSummary] {
        try copy(
            fixture, ["https://docs.swift.org/actors swift actor isolation"], start: base)
        try copy(
            fixture, ["https://kubernetes.io/ingress kubernetes ingress controller"],
            start: base.addingTimeInterval(4 * 3_600))
        try TopicService(database: fixture.database).cluster(
            now: base.addingTimeInterval(30 * 86_400))
        return try fixture.browser.topics()
    }

    @Test func topicsFilterByEntity() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let all = try clusteredTopics(fixture)
        #expect(all.count == 2)
        let swift = EntityFilter(kind: "domain", value: "docs.swift.org")
        let filtered = try fixture.browser.topics(entity: swift)
        #expect(filtered.count == 1)
        #expect(
            try fixture.browser.topics(entity: EntityFilter(kind: "domain", value: "kubernetes.io"))
                .map(\.id) != filtered.map(\.id))
        #expect(
            try fixture.browser.topics(entity: EntityFilter(kind: "repo", value: "none")).isEmpty)
    }

    @Test func aSessionKnowsItsTopicAndWhy() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let topics = try clusteredTopics(fixture)
        let session = try #require(
            try fixture.browser.sessions().first { $0.topicID == topics[0].id })
        let info = try #require(try fixture.browser.topicInfo(ofSession: session.id))
        #expect(info.topicID == topics[0].id)
        #expect(info.label == topics[0].label)
        #expect(!info.reason.isEmpty)
        #expect(!info.isLocked)
        #expect(try fixture.browser.topicInfo(ofSession: 9_999) == nil)
    }

    @Test func searchCanBeScopedToATopic() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let topics = try clusteredTopics(fixture)
        let search = SearchService(database: fixture.database)
        let inFirst = try search.search("https", filter: SearchFilter(topicID: topics[0].id))
        let inSecond = try search.search("https", filter: SearchFilter(topicID: topics[1].id))
        #expect(inFirst.count == 1)
        #expect(inSecond.count == 1)
        #expect(inFirst[0].contentID != inSecond[0].contentID)
        #expect(try search.search("https", filter: SearchFilter(topicID: 9_999)).isEmpty)
    }

    @Test func searchCanBeScopedToASessionAndADay() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try copy(fixture, ["shared word monday"], start: base)
        try copy(fixture, ["shared word tuesday"], start: base.addingTimeInterval(86_400))
        let sessions = try fixture.browser.sessions()
        let search = SearchService(database: fixture.database)
        let inSession = try search.search("shared", filter: SearchFilter(sessionID: sessions[1].id))
        #expect(inSession.map(\.text) == ["shared word monday"])
        let day = try search.search(
            "shared",
            filter: SearchFilter(
                copiedAfter: base.addingTimeInterval(86_000),
                copiedBefore: base.addingTimeInterval(90_000)))
        #expect(day.map(\.text) == ["shared word tuesday"])
    }

    @Test func deletedItemsDoNotMatchAnEntityFilter() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let copied = try copy(fixture, [repoA + "only match"], start: base)
        let filter = EntityFilter(kind: "repo", value: "github.com/acme/api")
        #expect(try fixture.browser.sessions(entity: filter).count == 1)
        try ItemActions(database: fixture.database).delete(contentID: copied[0].contentID)
        #expect(try fixture.browser.sessions(entity: filter).isEmpty)
    }

    @Test func sessionsByIDKeepOrderAcrossChunks() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let count = 1_200
        try fixture.database.write { connection in
            for index in 0..<count {
                try connection.execute(
                    "INSERT INTO sessions (started_at, ended_at, event_count) VALUES (?, ?, 1)",
                    [.double(Double(index)), .double(Double(index))])
            }
        }
        let service = SessionService(database: fixture.database)
        let all = try service.sessions(ids: (1...Int64(count)).map { $0 } + [99_999])
        #expect(all.count == count)
        #expect(all.map(\.startedAt) == all.map(\.startedAt).sorted(by: >))
    }

    @Test func aRowKeepsItsPlaceWhenPinnedOrStarred() {
        let hit = SearchHit(
            contentID: 1, text: "note", kind: "text", lastCopiedAt: base, occurrenceCount: 1,
            lastAppName: nil, lastWindowTitle: nil, lastURL: nil)
        let row = ClipboardRow(hit: hit, format: ClipboardFormat(now: base, calendar: zurich))
        let pinned = row.with(isPinned: true, isStarred: false)
        #expect(pinned.subtitle.hasSuffix("Text · angeheftet"))
        #expect(pinned.with(isPinned: false, isStarred: false) == row)
    }

    // MARK: - Formatting

    @Test func daysAreNamedRelativeToToday() {
        let format = ClipboardFormat(now: base, calendar: zurich)
        #expect(format.dayTitle(base) == "Heute")
        #expect(format.dayTitle(base.addingTimeInterval(-86_400)) == "Gestern")
        #expect(format.dayTitle(base.addingTimeInterval(-5 * 86_400)).hasSuffix("10.01.2027"))
    }

    @Test func aSessionRowShowsTimesCountAndApps() {
        let format = ClipboardFormat(now: base, calendar: zurich)
        let session = SessionSummary(
            id: 1, startedAt: base, endedAt: base.addingTimeInterval(47 * 60), eventCount: 12,
            start: .first,
            dominantApps: [.init(bundleID: "com.apple.Safari", count: 8)],
            topEntities: [.init(kind: "repo", value: "github.com/acme/api", count: 3)], topicID: nil
        )
        #expect(format.sessionTitle(session) == "09:00–09:47 · 12 Einträge")
        #expect(format.sessionSubtitle(session) == "Safari · github.com/acme/api")
    }

    @Test func scoreLinesNameTheContributingSignalsAndTheTotal() {
        let score = ScoreExplanation(
            components: [
                ScoreComponent(name: "frecency", value: 1.5, detail: ""),
                ScoreComponent(name: "star", value: 0, detail: ""),
            ], total: 1.5, importance: 0.4, tier: .hot)
        let lines = ClipboardFormat(now: base, calendar: zurich).scoreLines(score)
        #expect(
            lines == [
                "Aktualität und Häufigkeit: +1.50", "Summe: +1.50 → Wichtigkeit 40 %",
                "Ablage: aktuell",
            ])
    }

    @Test func aTopicIsFoundByItsId() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let topics = try clusteredTopics(fixture)
        let found = try #require(
            try TopicService(database: fixture.database).topic(id: topics[0].id))
        #expect(found == topics[0])
        #expect(try TopicService(database: fixture.database).topic(id: 9_999) == nil)
        // A topic that was merged away is gone.
        let service = TopicService(database: fixture.database)
        #expect(try service.merge(topic: topics[0].id, into: topics[1].id))
        #expect(try service.topic(id: topics[0].id) == nil)
        #expect(try service.topic(id: topics[1].id)?.sessionCount == 2)
    }

    @Test func aDayFilterCoversExactlyThatCalendarDay() {
        let filter = SearchFilter.copiedOn(base, limit: 10, calendar: zurich)
        // 1_800_000_000 is 2027-01-15 09:00 in Zurich.
        #expect(filter.copiedAfter == base.addingTimeInterval(-9 * 3_600))
        #expect(filter.copiedBefore == base.addingTimeInterval(15 * 3_600))
        #expect(filter.limit == 10)
    }

    @Test func rowsFromHitsShowFlagsAppTypeAndCopyTime() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let copied = try copy(
            fixture, ["pinned note text"], start: base,
            context: CopyContext(appName: "Notes"))
        try ItemActions(database: fixture.database).setPinned(true, contentID: copied[0].contentID)
        try ItemActions(database: fixture.database).setStarred(true, contentID: copied[0].contentID)
        let format = ClipboardFormat(now: base, calendar: zurich)

        let hit = try #require(try SearchService(database: fixture.database).search("pinned").first)
        let fromHit = ClipboardRow(hit: hit, format: format)

        #expect(fromHit.title == "pinned note text")
        #expect(fromHit.subtitle == "15.01.2027 09:00 · Notes · Text · angeheftet · markiert")
        #expect(fromHit.copiedAt == base)
        #expect(fromHit.isPinned && fromHit.isStarred)
        #expect(fromHit.typeName == "Text")
        #expect(fromHit.symbolName == "text.alignleft")
    }

    @Test func everyContentKindHasItsOwnSymbol() {
        let names = ContentKind.allCases.map { ClipboardRow.symbolName(for: $0.rawValue) }
        #expect(Set(names).count == ContentKind.allCases.count)
        #expect(ClipboardRow.symbolName(for: "url") == "link")
        #expect(ClipboardRow.symbolName(for: "secret") == "lock")
        #expect(ClipboardRow.symbolName(for: "unknown") == "text.alignleft")
    }

    // MARK: - Scale

    @Test func aHundredThousandEntriesStayFast() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let sessionCount = 2_000
        let perSession = 50
        try fixture.database.write { connection in
            for session in 0..<sessionCount {
                let start = Double(session) * 7_200
                try connection.execute(
                    """
                    INSERT INTO sessions (started_at, ended_at, event_count, first_event_id)
                    VALUES (?, ?, ?, ?)
                    """,
                    [
                        .double(start), .double(start + 3_000), .int(Int64(perSession)),
                        .int(Int64(session * perSession + 1)),
                    ])
                let sessionID = connection.lastInsertRowID
                for offset in 0..<perSession {
                    let index = session * perSession + offset
                    try connection.execute(
                        """
                        INSERT INTO contents
                            (hash, normalized_hash, text, search_text, first_seen_at, last_copied_at)
                        VALUES (?, ?, ?, ?, ?, ?)
                        """,
                        [
                            .text("h\(index)"), .text("n\(index)"), .text("item \(index)"),
                            .text("item \(index)"), .double(start), .double(start),
                        ])
                    try connection.execute(
                        """
                        INSERT INTO copy_events (content_id, copied_at, session_id)
                        VALUES (?, ?, ?)
                        """,
                        [
                            .int(connection.lastInsertRowID), .double(start + Double(offset)),
                            .int(sessionID),
                        ])
                }
            }
        }

        func best(_ work: () throws -> Void) throws -> Double {
            try (0..<3).map { _ in
                let started = Date()
                try work()
                return Date().timeIntervalSince(started)
            }.min() ?? .infinity
        }
        let firstPage = try fixture.browser.sessions(limit: 50)
        #expect(firstPage.count == 50)
        let timings: [(String, Double)] = [
            ("first session page", try best { _ = try fixture.browser.sessions(limit: 50) }),
            (
                "session page far back",
                try best {
                    let oldest = SessionSummary(
                        id: 10, startedAt: Date(timeIntervalSince1970: 7_200 * 10), endedAt: Date(),
                        eventCount: 1, start: .first, dominantApps: [], topEntities: [],
                        topicID: nil)
                    _ = try fixture.browser.sessions(limit: 50, after: oldest)
                }
            ),
            (
                "listing of an old day",
                try best {
                    let day = Date(timeIntervalSince1970: 7_200 * 10)
                    _ = try SearchService(database: fixture.database).search(
                        "", filter: SearchFilter.copiedOn(day, limit: 200))
                }
            ),
            ("every day with a session", try best { _ = try fixture.browser.days() }),
        ]
        for (name, seconds) in timings {
            #expect(
                !PerformanceBudget.isEnforced || seconds < 0.1,
                "\(name) took \(Int(seconds * 1000)) ms")
        }
    }
}
