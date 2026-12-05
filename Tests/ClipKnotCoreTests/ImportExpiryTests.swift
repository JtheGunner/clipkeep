import Foundation
import Testing

@testable import ClipKnotCore

/// The numbers an import announces before it writes entries that the retention would delete.
@Suite struct ImportExpiryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day = 86_400.0

    // Built at runtime so no secret-shaped literal sits in the source.
    private let token = "gh" + "p_" + String(repeating: "aB3dE6gH9j", count: 4)

    private struct Fixture {
        let temp: TemporaryDatabase
        let database: Database

        init() throws {
            temp = try TemporaryDatabase()
            database = try temp.open()
        }

        var store: ContentStore { ContentStore(database: database, sessions: nil) }

        func rows() throws -> Int {
            try database.read { connection in
                try connection.query(
                    """
                    SELECT (SELECT count(*) FROM contents) + (SELECT count(*) FROM copy_events)
                        + (SELECT count(*) FROM contents WHERE deleted_at IS NOT NULL)
                    """
                ) { Int($0.int(0)) }.first ?? 0
            }
        }

        func hide(_ id: Int64, now: Date) throws {
            _ = try ItemActions(database: database).delete(contentID: id, now: now)
        }
    }

    private final class RecordingSink: SecretSink, @unchecked Sendable {
        var handled = 0
        func handle(secret text: String, context: CopyContext, copiedAt: Date) { handled += 1 }
    }

    private func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * day) }

    /// What a maintenance pass right after the import deletes beyond what it would have deleted
    /// without the import.
    private func additionallyExpired(
        _ fixture: Fixture, importing: () throws -> Void
    ) throws -> Int {
        let ranking = RankingService(database: fixture.database)
        let before = try ranking.countExpired(olderThanDays: 30, now: now)
        try importing()
        let report = MaintenanceService(
            database: fixture.database, clipboardRetention: ClipboardRetention(period: .days30)
        ).run(now: now)
        #expect(report.failures.isEmpty)
        return report.expired - before
    }

    // MARK: - Text

    private func predicted(
        _ importer: TextImporter, _ text: String, endingAt end: Date
    ) throws -> Int {
        try importer.expiringCount(text: text, endingAt: end, olderThanDays: 30, now: now)
    }

    @Test func datedEntriesOlderThanThePeriodAreCounted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let importer = TextImporter(database: fixture.database, secretSink: nil)
        let text = "2020-03-01\n\nold one\n\nold two\n\n2027-01-14\n\nfresh one"
        let count = try predicted(importer, text, endingAt: now)
        #expect(count == 2)
        #expect(try fixture.rows() == 0)
        let expired = try additionallyExpired(fixture) {
            _ = try importer.run(text: text, source: "n.txt", endingAt: now)
        }
        #expect(expired == count)
    }

    @Test func entriesBackdatedBeforeTheOldestCopyAreCounted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        // The import ends one hour before this copy, which takes it past the cutoff.
        _ = try fixture.store.record(text: "live copy", copiedAt: daysAgo(30) + 1_800)
        let importer = TextImporter(database: fixture.database, secretSink: nil)
        let text = "first note\n---\nsecond note"
        let count = try predicted(importer, text, endingAt: now)
        #expect(count == 2)
        let expired = try additionallyExpired(fixture) {
            _ = try importer.run(text: text, source: "n.txt", endingAt: now)
        }
        #expect(expired == count)
    }

    @Test func anEntryExactlyAtTheCutoffIsNotCounted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let importer = TextImporter(database: fixture.database, secretSink: nil)
        #expect(try predicted(importer, "boundary note", endingAt: daysAgo(30)) == 0)
        #expect(try predicted(importer, "boundary note", endingAt: daysAgo(30) - 1) == 1)
    }

    @Test func skippedEntriesAreNotCounted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try fixture.store.record(text: "already there", copiedAt: daysAgo(1))
        let sink = RecordingSink()
        let importer = TextImporter(
            database: fixture.database, secretSink: sink,
            configuration: CaptureConfiguration(minimumLength: 3, maximumLength: 40))
        let text = [
            "2020-03-01", "twice in the file", "twice in the file", "already there", "ab",
            String(repeating: "x", count: 50), "export TOKEN=\(token)",
        ].joined(separator: "\n---\n")
        let count = try predicted(importer, text, endingAt: now)
        #expect(count == 1)
        #expect(sink.handled == 0)
        let expired = try additionallyExpired(fixture) {
            _ = try importer.run(text: text, source: "n.txt", endingAt: now)
        }
        #expect(expired == count)
    }

    @Test func restoredEntriesCountByTheirStoredTimeAndProtection() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let old = try fixture.store.record(text: "hidden old", copiedAt: daysAgo(100))
        let recent = try fixture.store.record(text: "hidden recent", copiedAt: daysAgo(2))
        let starred = try fixture.store.record(text: "hidden starred", copiedAt: daysAgo(100))
        let boarded = try fixture.store.record(text: "hidden boarded", copiedAt: daysAgo(100))
        _ = try ItemActions(database: fixture.database)
            .setStarred(true, contentID: starred.contentID)
        let boards = PasteboardStore(database: fixture.database)
        try boards.add(
            contentID: boarded.contentID, to: boards.create(name: "Arbeit").id)
        for entry in [old, recent, starred, boarded] {
            try fixture.hide(entry.contentID, now: daysAgo(1))
        }
        let importer = TextImporter(database: fixture.database, secretSink: nil)
        // The file dates these entries recently; a restored entry keeps its own time.
        let text = "hidden old\n---\nhidden recent\n---\nhidden starred\n---\nhidden boarded"
        let count = try predicted(importer, text, endingAt: now)
        #expect(count == 1)
        let expired = try additionallyExpired(fixture) {
            let report = try importer.run(text: text, source: "n.txt", endingAt: now)
            #expect(report.imported == 4)
        }
        #expect(expired == count)
    }

    @Test func aCancelledCountThrows() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let importer = TextImporter(database: fixture.database, secretSink: nil)
        #expect(throws: CancellationError.self) {
            try importer.expiringCount(
                text: "a note", endingAt: now, olderThanDays: 30, now: now,
                isCancelled: { true })
        }
    }

    // MARK: - Backup

    private func entry(
        _ text: String, copiedAt: [Date], pinned: Bool = false, starred: Bool = false,
        kind: String = "text"
    ) -> ExportDocument.Entry {
        ExportDocument.Entry(
            hash: ContentHashing.canonicalHash(text), text: text, kind: kind, pinned: pinned,
            starred: starred, copies: copiedAt.map { ExportDocument.Copy(copiedAt: $0) })
    }

    private func document(
        _ entries: [ExportDocument.Entry], pasteboards: [ExportDocument.Pasteboard] = []
    ) -> ExportDocument {
        ExportDocument(
            exportedAt: now, withheldSecrets: 0, clipboard: entries, snippets: [], notes: [],
            pasteboards: pasteboards, templates: [])
    }

    private func board(_ name: String, _ texts: String...) -> ExportDocument.Pasteboard {
        ExportDocument.Pasteboard(
            name: name, createdAt: now,
            entries: texts.map {
                ExportDocument.PasteboardEntry(
                    hash: ContentHashing.canonicalHash($0), addedAt: now)
            })
    }

    @Test func onlyUnprotectedOldCopiesOfABackupAreCounted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let old = daysAgo(100)
        _ = try fixture.store.record(text: "newer here", copiedAt: daysAgo(1))
        _ = try fixture.store.record(text: "expired already", copiedAt: daysAgo(200))
        let known = try fixture.store.record(text: "stored copy", copiedAt: old)
        try fixture.hide(known.contentID, now: daysAgo(1))
        let header: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        var picture = entry("Bild", copiedAt: [old], kind: "image")
        picture.imageData = Data(header + [UInt8](repeating: 7, count: 100))
        let backup = document(
            [
                entry("plain old", copiedAt: [old, daysAgo(90)]),
                entry("old and new", copiedAt: [old, daysAgo(2)]),
                entry("pinned old", copiedAt: [old], pinned: true),
                entry("starred old", copiedAt: [old], starred: true),
                entry("boarded old", copiedAt: [old]),
                entry("at the cutoff", copiedAt: [daysAgo(30)]),
                entry("newer here", copiedAt: [old]),
                entry("expired already", copiedAt: [old]),
                entry("stored copy", copiedAt: [old]),
                entry("export TOKEN=\(token)", copiedAt: [old]),
                entry("Bild ohne Daten", copiedAt: [old], kind: "image"),
                entry("no copies", copiedAt: []),
                picture,
            ],
            pasteboards: [board("Arbeit", "boarded old")])
        let importer = BackupImporter(database: fixture.database)
        let rows = try fixture.rows()
        let count = try importer.expiringCount(of: backup, olderThanDays: 30, now: now)
        // "plain old" and the image.
        #expect(count == 2)
        #expect(try fixture.rows() == rows)
        let expired = try additionallyExpired(fixture) { _ = try importer.run(backup) }
        #expect(expired == count)
    }

    @Test func aHiddenEntryRestoredByABackupIsCounted() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let hidden = try fixture.store.record(text: "hidden old", copiedAt: daysAgo(100))
        let starred = try fixture.store.record(text: "hidden starred", copiedAt: daysAgo(100))
        _ = try ItemActions(database: fixture.database)
            .setStarred(true, contentID: starred.contentID)
        try fixture.hide(hidden.contentID, now: daysAgo(1))
        try fixture.hide(starred.contentID, now: daysAgo(1))
        let importer = BackupImporter(database: fixture.database)
        let backup = document([
            entry("hidden old", copiedAt: [daysAgo(120)]),
            entry("hidden starred", copiedAt: [daysAgo(120)]),
        ])
        let count = try importer.expiringCount(of: backup, olderThanDays: 30, now: now)
        #expect(count == 1)
        let expired = try additionallyExpired(fixture) { _ = try importer.run(backup) }
        #expect(expired == count)
    }

    @Test func aPasteboardTheImportRejectsDoesNotProtect() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        _ = try PasteboardStore(database: fixture.database).create(name: "Arbeit")
        let importer = BackupImporter(database: fixture.database)
        let backup = document(
            [
                entry("in a nameless board", copiedAt: [daysAgo(100)]),
                entry("in a taken name", copiedAt: [daysAgo(100)]),
                entry("in an existing board", copiedAt: [daysAgo(100)]),
            ],
            pasteboards: [
                board("  ", "in a nameless board"), board(" Arbeit ", "in a taken name"),
                board("arbeit", "in an existing board"),
            ])
        let count = try importer.expiringCount(of: backup, olderThanDays: 30, now: now)
        #expect(count == 2)
        let expired = try additionallyExpired(fixture) { _ = try importer.run(backup) }
        #expect(expired == count)
    }

    @Test func oldHashesOfABackupAreNotCountedTwice() throws {
        let fixture = try Fixture()
        defer { fixture.temp.remove() }
        let stored = "stored\r\ncopy"
        let boarded = "boarded\r\nold"
        let known = try fixture.store.record(text: stored, copiedAt: daysAgo(100))
        try fixture.hide(known.contentID, now: daysAgo(1))
        var board = board("Arbeit")
        board.entries = [
            ExportDocument.PasteboardEntry(
                hash: ContentHashing.exactHash(boarded), addedAt: now)
        ]
        var entries = [
            entry(stored, copiedAt: [daysAgo(100)]), entry(boarded, copiedAt: [daysAgo(100)]),
        ]
        for index in entries.indices {
            entries[index].hash = ContentHashing.exactHash(entries[index].text)
        }
        let backup = document(entries, pasteboards: [board])
        let importer = BackupImporter(database: fixture.database)
        let count = try importer.expiringCount(of: backup, olderThanDays: 30, now: now)
        #expect(count == 0)
        let expired = try additionallyExpired(fixture) { _ = try importer.run(backup) }
        #expect(expired == count)
    }
}
