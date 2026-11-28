import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct NextPasteSuggestionTests {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)
    private let terminal = "com.example.terminal"
    private let mail = "com.example.mail"

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
        }
    }

    private func minutes(_ value: Double) -> Date { origin.addingTimeInterval(value * 60) }

    @discardableResult
    private func copy(_ text: String, at minute: Double, in fixture: Fixture) throws -> Int64 {
        try fixture.store.record(
            text: text, copiedAt: minutes(minute),
            context: CopyContext(appBundleID: "com.example.notes", appName: "Notes")
        ).contentID
    }

    private func paste(
        _ id: Int64, into app: String?, at minute: Double, in fixture: Fixture
    ) throws {
        try fixture.database.write { connection in
            try connection.execute(
                "INSERT INTO paste_events (content_id, pasted_at, app_bundle_id) VALUES (?, ?, ?)",
                [.int(id), SQLValue(minutes(minute)), SQLValue(app)])
        }
    }

    private func suggest(
        _ fixture: Fixture, app: String? = nil, at minute: Double,
        configuration: SuggestionConfiguration = .default
    ) throws -> [Suggestion] {
        try NextPasteSuggester(database: fixture.database, configuration: configuration)
            .suggestions(for: SuggestionContext(targetBundleID: app, now: minutes(minute)))
    }

    // MARK: - Signals

    @Test func whatFollowedTheLastPasteBeforeIsSuggestedFirst() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let pull = try copy("git pull --rebase", at: 0, in: fixture)
        let deploy = try copy("./deploy.sh staging", at: 1, in: fixture)
        let other = try copy("ls -la", at: 2, in: fixture)
        // Two earlier rounds, a day apart, then the pull again.
        for day in [1.0, 2.0] {
            try paste(pull, into: terminal, at: day * 1_440, in: fixture)
            try paste(deploy, into: terminal, at: day * 1_440 + 1, in: fixture)
        }
        try paste(other, into: terminal, at: 3 * 1_440 - 600, in: fixture)
        try paste(pull, into: terminal, at: 3 * 1_440, in: fixture)

        let suggestions = try suggest(fixture, app: nil, at: 3 * 1_440 + 1)

        #expect(suggestions.first?.contentID == deploy)
        #expect(suggestions.first?.reasons.contains(.sequence) == true)
        #expect(!suggestions.map(\.contentID).contains(pull), "the last paste is not repeated")
    }

    @Test func aLastPasteThatIsTooOldStartsNoSequence() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let first = try copy("first step", at: 0, in: fixture)
        let second = try copy("second step", at: 1, in: fixture)
        try paste(first, into: nil, at: 1_440, in: fixture)
        try paste(second, into: nil, at: 1_441, in: fixture)
        try paste(first, into: nil, at: 2_880, in: fixture)

        let late = try suggest(fixture, at: 2_880 + 31)
        #expect(late.isEmpty)
        let soon = try suggest(fixture, at: 2_880 + 5)
        #expect(soon.map(\.contentID) == [second])
    }

    @Test func entriesPastedIntoTheTargetAppAreSuggestedThere() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let greeting = try copy("Hello and thank you.", at: 0, in: fixture)
        let command = try copy("htop", at: 1, in: fixture)
        for day in 1...3 {
            try paste(greeting, into: mail, at: Double(day) * 1_440, in: fixture)
            try paste(command, into: terminal, at: Double(day) * 1_440 + 60, in: fixture)
        }

        let inMail = try suggest(fixture, app: mail, at: 5 * 1_440)
        let inTerminal = try suggest(fixture, app: terminal, at: 5 * 1_440)

        #expect(inMail.first?.contentID == greeting)
        #expect(inMail.first?.reasons == [.targetApp])
        #expect(inTerminal.first?.contentID == command)
    }

    @Test func entriesOfTheRunningSessionAreSuggestedAndFadeWithThePause() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let older = try copy("old note from yesterday", at: 0, in: fixture)
        let fresh = try copy("ticket EX-4711", at: 3_000, in: fixture)

        let running = try suggest(fixture, at: 3_005)
        #expect(running.map(\.contentID) == [fresh])
        #expect(running.first?.reasons == [.session])
        #expect(!running.map(\.contentID).contains(older))

        let afterPause = try suggest(fixture, at: 3_000 + 26)
        #expect(afterPause.isEmpty, "the session ended 25 minutes after its last copy")
    }

    @Test func entriesOfTheSameTopicCountWithTheRunningSession() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let earlier = try copy("kubectl rollout restart deployment/web", at: 0, in: fixture)
        try copy("helm upgrade web ./charts/web", at: 1, in: fixture)
        let current = try copy("kubectl rollout status deployment/web", at: 3_000, in: fixture)
        try copy("helm upgrade web ./charts/web --dry-run", at: 3_001, in: fixture)
        try TopicService(database: fixture.database).cluster(now: minutes(4_000))
        let sharedTopic = try fixture.database.read { connection in
            try connection.query("SELECT count(DISTINCT topic_id) FROM sessions") { $0.int(0) }
                .first
        }
        try #require(sharedTopic == 1, "the fixture needs both sessions in one topic")

        var configuration = SuggestionConfiguration.default
        configuration.limit = 5
        let suggestions = try suggest(fixture, at: 3_002, configuration: configuration)

        #expect(suggestions.map(\.contentID).contains(earlier))
        #expect(suggestions.map(\.contentID).contains(current))
        #expect(suggestions.first { $0.contentID == earlier }?.reasons == [.topic])
    }

    // MARK: - What is never suggested

    @Test func deletedEntriesAndSecretsAreNeverSuggested() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let kept = try copy("kept entry", at: 0, in: fixture)
        let deleted = try copy("deleted entry", at: 1, in: fixture)
        let secret = try fixture.store.record(
            text: "parked placeholder", copiedAt: minutes(2), context: CopyContext(),
            kind: .secret
        ).contentID
        _ = try ItemActions(database: fixture.database).delete(
            contentID: deleted, now: minutes(3))
        for id in [kept, deleted, secret] {
            try paste(id, into: terminal, at: 1_440 + Double(id), in: fixture)
        }

        let suggestions = try suggest(fixture, app: terminal, at: 5 * 1_440)

        #expect(suggestions.map(\.contentID) == [kept])
    }

    @Test func onlyWhatWasKnownBeforeTheMomentCounts() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let entry = try copy("future entry", at: 100, in: fixture)
        try paste(entry, into: terminal, at: 200, in: fixture)

        let before = try suggest(fixture, app: terminal, at: 150)
        let after = try suggest(fixture, app: terminal, at: 5_000)

        #expect(before.isEmpty)
        #expect(after.map(\.contentID) == [entry])
    }

    @Test func theLimitAndAMinimumScoreKeepTheListShort() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        var ids: [Int64] = []
        for index in 0..<6 {
            ids.append(try copy("entry number \(index)", at: Double(index), in: fixture))
        }
        for (round, id) in ids.enumerated() {
            for day in 1...(round + 1) {
                try paste(id, into: terminal, at: Double(day) * 1_440 + Double(round), in: fixture)
            }
        }
        var configuration = SuggestionConfiguration.default
        configuration.limit = 2

        let suggestions = try suggest(
            fixture, app: terminal, at: 10 * 1_440, configuration: configuration)

        #expect(suggestions.count == 2)
        #expect(suggestions.map(\.contentID) == [ids[5], ids[4]])
        #expect(
            try suggest(fixture, app: terminal, at: 10 * 1_440, configuration: .init()).count == 3)
    }

    // MARK: - Palette rows, switch and log

    @Test func theRowsAreMarkedWithTheirReasons() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let greeting = try copy("Hello and thank you.", at: 0, in: fixture)
        try paste(greeting, into: mail, at: 1_440, in: fixture)
        let suggestions = PasteSuggestions(database: fixture.database, control: PasteControl())

        let rows = try suggestions.rows(targetBundleID: mail, now: minutes(2 * 1_440))

        #expect(rows.count == 1)
        #expect(rows.first?.contentID == greeting)
        #expect(rows.first?.isSuggested == true)
        #expect(rows.first?.subtitle.hasPrefix("Vorschlag: Ziel-App · ") == true)
        #expect(rows.first?.text == "Hello and thank you.")
    }

    @Test func switchingSuggestionsOffShowsNothingAndLogsNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let greeting = try copy("Hello and thank you.", at: 0, in: fixture)
        let control = PasteControl(suggestsNextPaste: true)
        let suggestions = PasteSuggestions(database: fixture.database, control: control)
        try suggestions.recordPaste(contentID: greeting, targetBundleID: mail, at: minutes(1_440))
        #expect(
            try suggestions.rows(targetBundleID: mail, now: minutes(2 * 1_440)).count == 1)

        try control.setSuggestsNextPaste(false)
        try suggestions.recordPaste(contentID: greeting, targetBundleID: mail, at: minutes(1_500))

        #expect(try suggestions.rows(targetBundleID: mail, now: minutes(2 * 1_440)).isEmpty)
        let logged = try fixture.database.read {
            try $0.query("SELECT count(*) FROM paste_events") { $0.int(0) }.first
        }
        #expect(logged == 1)
    }

    @Test func theLogHoldsIdsAndAppsOnlyAndGoesWithTheEntry() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let id = try copy("some text", at: 0, in: fixture)
        let suggestions = PasteSuggestions(database: fixture.database, control: PasteControl())
        try suggestions.recordPaste(contentID: id, targetBundleID: nil, at: minutes(5))

        let columns = try fixture.database.read {
            try $0.query("SELECT name FROM pragma_table_info('paste_events') ORDER BY cid") {
                $0.text(0)
            }
        }
        #expect(columns == ["id", "content_id", "pasted_at", "app_bundle_id"])

        try fixture.database.write {
            try $0.execute("DELETE FROM contents WHERE id = ?", [.int(id)])
        }
        let remaining = try fixture.database.read {
            try $0.query("SELECT count(*) FROM paste_events") { $0.int(0) }.first
        }
        #expect(remaining == 0)
    }

    @Test func hitsKeepTheRequestedOrderAndSkipDeletedEntries() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let first = try copy("first", at: 0, in: fixture)
        let second = try copy("second", at: 1, in: fixture)
        let gone = try copy("gone", at: 2, in: fixture)
        _ = try ItemActions(database: fixture.database).delete(contentID: gone, now: minutes(3))

        let hits = try SearchService(database: fixture.database)
            .hits(ids: [second, gone, 9_999, first])

        #expect(hits.map(\.text) == ["second", "first"])
    }

    // MARK: - Setting

    @Test func suggestingIsOnByDefaultAndSurvivesARestart() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())

        let first = try PasteControl(settings: settings)
        #expect(first.suggestsNextPaste)
        try first.setSuggestsNextPaste(false)

        #expect(try !PasteControl(settings: settings).suggestsNextPaste)
    }

    @Test func aCorruptSuggestionSettingFallsBackToSuggesting() throws {
        let temp = try TemporaryDatabase()
        defer { temp.remove() }
        let settings = SettingsStore(database: try temp.open())
        try settings.set("maybe", for: "paste.suggestNext")
        var reported = false

        let control = PasteControl.loadOrDefault(
            settings: settings, onError: { _ in reported = true })

        #expect(control.suggestsNextPaste)
        #expect(reported)
    }
}
