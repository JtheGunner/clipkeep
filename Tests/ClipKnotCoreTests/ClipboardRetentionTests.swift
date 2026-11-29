import Foundation
import Testing

@testable import ClipKnotCore

@Suite struct ClipboardRetentionTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database
        let store: ContentStore
        let settings: SettingsStore

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
            store = ContentStore(database: database)
            settings = SettingsStore(database: database)
        }

        func retention() throws -> ClipboardRetention {
            try ClipboardRetention(settings: settings, database: database)
        }

        func count(_ table: String) throws -> Int64 {
            try database.read { try $0.query("SELECT count(*) FROM \(table)") { $0.int(0) } }[0]
        }
    }

    private func daysAgo(_ days: Double, extraSeconds: Double = 0) -> Date {
        now.addingTimeInterval(-days * 86_400 + extraSeconds)
    }

    private func run(_ fixture: Fixture, _ retention: ClipboardRetention) -> MaintenanceReport {
        MaintenanceService(database: fixture.database, clipboardRetention: retention).run(now: now)
    }

    @Test func foreverIsTheDefaultAndDeletesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "ancient entry of the history", copiedAt: daysAgo(5_000))
        let retention = try fixture.retention()
        #expect(retention.period == .forever)
        let report = run(fixture, retention)
        #expect(report.expired == 0)
        #expect(report.failures.isEmpty)
        #expect(try fixture.count("contents") == 1)
    }

    @Test func aMaintenancePassWithoutRetentionDeletesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "ancient entry of the history", copiedAt: daysAgo(5_000))
        _ = MaintenanceService(database: fixture.database).run(now: now)
        #expect(try fixture.count("contents") == 1)
    }

    @Test(arguments: [RetentionPeriod.days30, .days90, .days365])
    func theBoundaryIsExactToTheSecond(period: RetentionPeriod) throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let days = try #require(period.days)
        _ = try fixture.store.record(
            text: "just past the limit", copiedAt: daysAgo(days, extraSeconds: -1))
        _ = try fixture.store.record(text: "exactly on the limit", copiedAt: daysAgo(days))
        _ = try fixture.store.record(
            text: "just inside the limit", copiedAt: daysAgo(days, extraSeconds: 1))
        let retention = try fixture.retention()
        try retention.confirm(period)
        #expect(run(fixture, retention).expired == 1)
        let texts = try fixture.database.read {
            try $0.query("SELECT text FROM contents ORDER BY text") { $0.text(0) }
        }
        #expect(texts == ["exactly on the limit", "just inside the limit"])
    }

    @Test func ageFollowsTheLastCopyNotTheFirstCapture() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "copied again recently", copiedAt: daysAgo(200))
        _ = try fixture.store.record(text: "copied again recently", copiedAt: daysAgo(2))
        let retention = try fixture.retention()
        try retention.confirm(.days30)
        #expect(run(fixture, retention).expired == 0)
        #expect(try fixture.count("contents") == 1)
    }

    @Test func pinnedStarredDeletedAndLiveSecretEntriesStay() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let actions = ItemActions(database: fixture.database)
        let pinned = try fixture.store.record(text: "old pinned entry", copiedAt: daysAgo(400))
        let starred = try fixture.store.record(text: "old starred entry", copiedAt: daysAgo(400))
        let binned = try fixture.store.record(text: "old entry in the bin", copiedAt: daysAgo(400))
        _ = try fixture.store.record(text: "old plain entry", copiedAt: daysAgo(400))
        try actions.setPinned(true, contentID: pinned.contentID, now: now)
        try actions.setStarred(true, contentID: starred.contentID, now: now)
        try actions.delete(contentID: binned.contentID, now: now)
        let retention = try fixture.retention()
        try retention.confirm(.days30)
        #expect(run(fixture, retention).expired == 1)
        let texts = try fixture.database.read {
            try $0.query("SELECT text FROM contents ORDER BY text") { $0.text(0) }
        }
        #expect(texts == ["old entry in the bin", "old pinned entry", "old starred entry"])
    }

    @Test func snippetsAreNeverTouched() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let snippets = SnippetStore(database: fixture.database)
        _ = try snippets.add(
            text: "kubectl get pods -n kube-system", language: .shell, origin: .manual,
            appName: nil, at: daysAgo(900))
        _ = try fixture.store.record(text: "old plain entry", copiedAt: daysAgo(900))
        let retention = try fixture.retention()
        try retention.confirm(.days30)
        #expect(run(fixture, retention).expired == 1)
        #expect(try fixture.count("snippets") == 1)
    }

    @Test func dependentDataAndEmptySessionsAreCleanedToo() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        for index in 0..<3 {
            _ = try fixture.store.record(
                text: "old note number \(index) about https://example.com/page\(index)",
                copiedAt: daysAgo(300))
        }
        _ = try fixture.store.record(text: "fresh note stays", copiedAt: daysAgo(1))
        let retention = try fixture.retention()
        try retention.confirm(.days90)
        #expect(run(fixture, retention).expired == 3)
        #expect(try fixture.count("contents") == 1)
        #expect(try fixture.count("copy_events") == 1)
        #expect(try fixture.count("sessions") == 1)
        for table in ["entities", "content_links"] {
            let orphans = try fixture.database.read {
                try $0.query(
                    "SELECT count(*) FROM \(table) WHERE content_id NOT IN (SELECT id FROM contents)"
                ) { $0.int(0) }
            }
            #expect(orphans == [0], "\(table) has orphans")
        }
        let bands = try fixture.database.read {
            try $0.query(
                "SELECT count(*) FROM content_bands WHERE content_id NOT IN (SELECT id FROM contents)"
            ) { $0.int(0) }
        }
        #expect(bands == [0])
    }

    @Test func choosingAPeriodThatWouldDeleteAsksFirstAndSavesNothing() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "old plain entry", copiedAt: daysAgo(100))
        _ = try fixture.store.record(text: "fresh entry", copiedAt: daysAgo(1))
        let retention = try fixture.retention()
        #expect(try retention.choose(.days30, now: now) == .needsConfirmation(affected: 1))
        #expect(retention.period == .forever)
        #expect(try fixture.settings.string(ClipboardRetention.periodKey) == nil)
        #expect(run(fixture, retention).expired == 0)
    }

    @Test func aPeriodWithNothingToDeleteIsAppliedWithoutAsking() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "fresh entry", copiedAt: daysAgo(1))
        let retention = try fixture.retention()
        #expect(try retention.choose(.days30, now: now) == .applied)
        #expect(retention.period == .days30)
    }

    @Test func aConfirmedPeriodIsNotAskedAgainButAnotherOneIs() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "old plain entry", copiedAt: daysAgo(400))
        let retention = try fixture.retention()
        try retention.confirm(.days90)
        #expect(try retention.choose(.forever, now: now) == .applied)
        #expect(try retention.choose(.days90, now: now) == .applied)
        #expect(try retention.choose(.days30, now: now) == .needsConfirmation(affected: 1))
    }

    @Test func choiceAndConfirmationSurviveARestart() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "old plain entry", copiedAt: daysAgo(400))
        try fixture.retention().confirm(.days365)
        let reloaded = try fixture.retention()
        #expect(reloaded.period == .days365)
        _ = try reloaded.choose(.forever, now: now)
        #expect(try fixture.retention().period == .forever)
        #expect(try fixture.retention().choose(.days365, now: now) == .applied)
    }

    @Test func aMissingOrInvalidSavedValueFallsBackToForever() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        try fixture.settings.set("7", for: ClipboardRetention.periodKey)
        try fixture.settings.set("7,junk", for: ClipboardRetention.confirmedKey)
        let retention = try fixture.retention()
        #expect(retention.period == .forever)
        #expect(try retention.choose(.days30, now: now) == .applied)
    }

    @Test func countExpiredMatchesWhatDeleteExpiredRemoves() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        for index in 0..<4 {
            _ = try fixture.store.record(text: "old entry \(index)", copiedAt: daysAgo(100))
        }
        let ranking = RankingService(database: fixture.database)
        #expect(try ranking.countExpired(olderThanDays: 90, now: now) == 4)
        #expect(try ranking.deleteExpired(olderThanDays: 90, now: now, batchSize: 3) == 4)
        #expect(try ranking.countExpired(olderThanDays: 90, now: now) == 0)
    }
}
